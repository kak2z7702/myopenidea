## Как сейчас работают скрипты в HTTP-клиенте

Номера строк указаны по ветке `main`. Ветка `fork-tooling` содержит `main` целиком, и код `crates/ide-http` и `src/features/http-client` в них совпадает (сверили `git diff main` 12.12.2026). Реализацию делаем в ветке от `main`.

1. Разбор. `crates/ide-http/src/parse.rs`: блоки делятся по `###`, первый блок начинается с начала файла. Преамбула пропускает комментарии, `# @name` и `@var` до строки запроса. После строки запроса `body_and_handlers` (строка 241) собирает тело и обработчики ответа: `> {% … %}` и `> file.js` становятся `ResponseHandler::{Inline, File}` (строка 50) в `RawRequest` (строка 57).
2. Переменные. `crates/ide-http/src/env.rs`: `Resolver { file_vars, env, globals, env_first }` (строка 287). `lookup` (строка 297) при выбранном окружении ищет по порядку: окружение, `client.global`, `@var` файла. Без окружения: `client.global`, файл, окружение. Если имени нигде нет, пробует `dynamic()` (строка 255).
3. Подготовка. `crates/ide-http/src/exec.rs::prepare` (строка 79) подставляет переменные. `crates/ide-http/src/lib.rs::prepare_run` (строка 126) проверяет, что `> file.js` лежит внутри проекта (`outside_project`, строка 154), и возвращает `PreparedRun` (строка 45).
4. Отправка. `execute_prepared` отправляет запрос и вызывает `script::run_handlers` (`crates/ide-http/src/script.rs`, строка 72) на копии `globals`. Изменения возвращаются как `GlobalsDelta` (строка 46), вызывающий применяет их к живой карте.
5. Движок. `script.rs`: rquickjs, на каждый обработчик отдельный runtime, лимиты `HANDLER_BUDGET` 500 мс, `HANDLER_MEMORY` 64 МБ, `HANDLER_STACK` 1 МБ (строки 20–23). Данные ответа передаются JSON-прелюдией, результат читается из `__result`. `client.log` принимает один аргумент.
6. Вывод. `HttpScriptResult { tests, logs, error }` (строка 37) лежит в `HttpExchange.script` (`crates/ide-http/src/history.rs`, строка 43). Вкладка **Tests** в `src/features/http-client/HttpClientView.tsx` (строки 172, 240, 287).
7. Вызывающие. Команда IDE `crates/ide-host/src/ops/http.rs` (строка 45, `ide_http::run`) и MCP-инструмент `crates/ide-host/src/mcp/http.rs` (строки 162 и 188: сначала `prepare_run`, пользователь подтверждает показанный запрос, потом `execute_prepared`). «Convert to cURL and Copy» идёт через `ide_http::curl` (`lib.rs`, строка 198), обработчики там не выполняются.

Где не хватает:

- `< {% … %}` в преамбуле не распознаётся вовсе: такие строки попадают в поиск строки запроса.
- После строки запроса `body_and_handlers` (строки 283–285) пропускает только первую строку `< {%`. Остальные строки многострочного блока уходят в тело.
- Документация (`docs/en/guide/http-client.mdx`, раздел «Not supported») прямо называет скрипты перед запросом и Crypto API неподдерживаемыми.

## Сверка с HTTP Client JetBrains

Синтаксис и API должны совпадать с HTTP Client в IDE JetBrains. Сверяли по документации IntelliJ IDEA 2026.3 (страницы читали 12.12.2026):

- [HTTP Client](https://www.jetbrains.com/help/idea/http-client-in-product-code-editor.html), раздел «Use response handler and pre-request scripts» — синтаксис `< {% %}` и `< путь`, вывод, `import`;
- [HTTP request and response reference](https://www.jetbrains.com/help/idea/http-response-reference.html), раздел «Request properties» — объект `request`;
- [HTTP Client reference](https://www.jetbrains.com/help/idea/http-client-reference.html) — объект `client`, `client.global`, `client.global.headers`;
- [HTTP Client variables](https://www.jetbrains.com/help/idea/http-client-variables.html) — области и порядок переменных, per-request variables, динамические переменные;
- [HTTP Client Crypto API reference](https://www.jetbrains.com/help/idea/http-client-crypto-api-reference.html) — `crypto`, `crypto.hmac`, `crypto.subtle`, `jwt`;
- [Exploring the HTTP request syntax](https://www.jetbrains.com/help/idea/exploring-http-syntax.html) — `sleep`, `setTimeout`, пути обработчиков, `{{$projectRoot}}`.

Подтверждено документацией JetBrains и вошло в change:

- Блок `< {% … %}` и строка `< путь` над строкой запроса, между ними могут быть пустые строки. Скрипт может стоять в начале файла без `###`. Комментариев между скриптом и строкой запроса в просмотренных примерах нет, их мы разрешаем сами (решение 18).
- Порядок переменных: окружение, `client.global`, `@`-переменные файла, `request.variables` («if variable names conflict, the value of the variable higher on the list will be used», страница HTTP Client variables). Переменные запроса видны только в запросе под скриптом. Про приватное и публичное окружение страница сама себе противоречит: в списке областей «In case of a name conflict, public variables take precedence over private ones», а ниже «private files take precedence over public files». Наш порядок (приватное выше публичного) совпадает со второй фразой и с тем, как код работает сейчас.
- `request.variables.get(name)` и `request.environment.get(name)` возвращают `null`, если переменной нет. `environment.get` по тексту таблицы «retrieves a value of the environment variable identified by its `name`», то есть читает переменные окружения, а не все области (решение 19).
- `request.headers` — два метода: «`all`: returns the array containing the values of all headers of the current request» и «`findByName(name)`: retrieves the value of the header identified by the `name` parameter». У элементов массива `all()` есть `name`, `getRawValue` и `tryGetSubstitutedValue()`. Что именно возвращает `findByName`, строку или такой же объект, из таблицы однозначно не следует (решение 6).
- `request.url` и `request.body` — `getRaw()` и `tryGetSubstituted()`; `request.method` — строка.
- `crypto`: `updateWithText(text, encoding)` с UTF-8 по умолчанию, `updateWithHex(hex)`, `updateWithBase64(base64, urlSafe)`, `withTextSecret(secret, encoding)`, `withHexSecret(hex)`, `withBase64Secret(base64, urlSafe)`, `digest().toHex()`, `digest().toBase64(urlSafe)`. В примерах Crypto API reference есть `crypto.hmac.sha256()`, `crypto.sha256()` и `crypto.hmac.sha3('512')`; `crypto.hmac.sha512()` и `crypto.hmac.sha3('256')` названы в тексте той же страницы, не в примерах. Словами хеш-функции перечислены на странице HTTP Client variables: «cryptographic hash functions, such as SHA-1, SHA-256, SHA-512, MD5». Имена методов `crypto.sha1()`, `crypto.sha384()`, `crypto.sha512()`, `crypto.md5()` и `crypto.hmac.sha1()`, `crypto.hmac.sha384()`, `crypto.hmac.md5()` в документации не встречаются, есть только в стабах httpyac (решение 4).
- `client.global.set/get/isEmpty/clear/clearAll`, `client.log`.

Документация молчит, решили сами (раздел «Принятые решения» ниже):

- что происходит с запросом при ошибке скрипта;
- что делает `client.exit()` в скрипте перед запросом: страница HTTP Client reference пишет только «Terminates execution of the response handler script»;
- выполняется ли скрипт при «Convert to cURL and Copy»;
- что возвращает `findByName`: заголовок или его значение. Таблица пишет «retrieves the value of the header»;
- какие ещё алгоритмы есть у `crypto` и `crypto.hmac`, какие значения принимает `encoding`;
- порядок переменных без выбранного окружения. Сейчас он такой, как в пункте 2 выше, и мы его не меняем.

Сверили также с копией JavaScript-стабов JetBrains в httpyac ([http-client.common.ts](https://github.com/AnWeber/httpyac/blob/main/src/plugins/intellij/api/stubs/http-client.common.ts), [http-client.pre-request.ts](https://github.com/AnWeber/httpyac/blob/main/src/plugins/intellij/api/stubs/http-client.pre-request.ts), [http-client.crypto.ts](https://github.com/AnWeber/httpyac/blob/main/src/plugins/intellij/api/stubs/http-client.crypto.ts)). Это сторонний проект, поэтому стабы — подсказка, а не источник требований: по ним мы выбирали, где документация молчит. По ним `findByName` возвращает объект заголовка или `null`, и это мы взяли как решение OpenIDEA, а не как API JetBrains, у `request.variables` есть ещё `isEmpty/clear/clearAll`, а `crypto` и `crypto.hmac` дают `sha1`, `sha256`, `sha384`, `sha512` и `md5`. С настоящим HTTP Client JetBrains это не сверяли.

Есть у JetBrains, но не входит в change (список — в proposal.md, «Вне объёма», что происходит при вызове — решение 8): `crypto.subtle`, `jwt.*`, `crypto.hmac.sha3`, коллекции в переменных, `request.iteration()`, `request.templateValue()`, `client.global.headers`, `client.variables`, динамические переменные как переменные JavaScript, `sleep`, `setTimeout`, `await`, `={% %}` и `import`, абсолютные пути и `{{$projectRoot}}` в пути скрипта.

## Решение

### 1. Пример

Пример повторяет пример HMAC из документации JetBrains, только подпись считается от строки запроса.

```http
### Баланс
< {%
    const ts = Date.now().toString();
    const query = "timestamp=" + ts;
    const sig = crypto.hmac.sha256()
        .withTextSecret(request.environment.get("api_secret"))
        .updateWithText(query)
        .digest().toHex();
    request.variables.set("ts", ts);
    request.variables.set("sig", sig);
%}
GET {{host}}/api/v3/account?timestamp={{ts}}&signature={{sig}}
X-API-KEY: {{api_key}}
```

### 2. Разбор (`parse.rs`)

- `ResponseHandler` переименовать в общий `Script { Inline(String), File(String) }`. В `RawRequest` добавить `pre_scripts: Vec<Script>`, поле обработчиков ответа остаётся.
- В преамбуле `< {%` открывает блок до `%}`, `< path` до строки запроса становится `Script::File`. Строки внутри блока не проверяются как строка запроса, `@var` или `# @name`. Пустые строки между скриптом и строкой запроса допускаются, как в примерах JetBrains, комментарии тоже (решение 18).
- Внутри `< {% … %}` директивы `import` и `run` из change `http-import-run` не распознаются: строки блока — текст скрипта, и JavaScript-`import` внутри блока директивой не считается.
- После строки запроса блок `< {% … %}` пропускается целиком, до `%}`. В тело он не попадает и не выполняется.
- Блоки `< {%` и `> {%` распознаются и в цикле заголовков (`parse.rs`, цикл до пустой строки после строки запроса). Сейчас блок сразу за заголовками без пустой строки до него не доходит до `body_and_handlers`, а его строки вида `x: 1` становятся заголовками. `> {%` в цикле заголовков начинает обработчик ответа, `< {%` пропускается целиком, как в теле.
- Строка запроса (`line` в `HttpRequestBlock`, на неё смотрит гаттер) остаётся строкой с методом и URL, а не строкой начала скрипта. `start_line` по-прежнему первая строка блока после `###`, поэтому скрипт над запросом входит в диапазон `start_line..end_line`. Change `http-import-run` сдвигает `start_line` запроса только за строки `run`, которые стоят в самом начале блока (его design.md, раздел 2). Скрипты блока принадлежат запросу этого блока, где бы они ни стояли относительно директив `run`; запись `run` скриптов не получает. ⌘Enter в любом месте блока запроса, в том числе на строках скрипта над `run #имя`, находит этот запрос; на самой строке `run` — запись `run`, потому что записи `run` стоят в списке раньше запроса блока. Если в блоке есть скрипт, но нет строки запроса, разбор даёт ошибку «pre-request script has no request below it» с номером строки скрипта (решение 20).
- Ошибки разбора. Блок `< {%` должен закрыться внутри своего блока и без текста после `%}` на той же строке, иначе часть JavaScript ушла бы как строка запроса, заголовок или тело. `take_pre_request` отвечает ошибками «pre-request script is not closed by `%}` before the next ### (line N)», «unexpected text after `%}` of a pre-request script (line N)» и, для блока после строки запроса, «unexpected closing `%}` in a comment (line N)», если закрывающий `%}` стоит после `//` или внутри незакрытого `/*`. `validate_boundaries` проходит по всему файлу и отвечает «unexpected closing `%}` after inline script (line N)» на лишний `%}` после закрытого блока `< {%`, даже если `###` унёс его в другой блок; шаблон тела вроде `{% raw %}` сбалансирован и ошибки не даёт. Ошибка разбора — ошибка всего файла: гаттер очищается, ни один запрос не отправляется (решение 21). Случаи собраны в `crates/ide-http/tests/fixtures/splitting.json`.

### 3. Переменные (`env.rs`)

В `Resolver` добавить слой `request_vars: &HashMap<String, String>`. Он встаёт последним перед динамическими переменными, остальные слои остаются на своих местах. `$shared` сейчас лежит внутри слоя окружения (`envs.variables(env)` сливает выбранное окружение и `$shared`), поэтому в полном списке он стоит отдельной строкой.

С выбранным окружением порядок такой:

1. выбранное окружение из `http-client.private.env.json`;
2. выбранное окружение из `http-client.env.json`;
3. `$shared` приватного файла;
4. `$shared` публичного файла;
5. `client.global`;
6. `@var` файла;
7. `request.variables`;
8. динамические (`$uuid`, `$timestamp` и другие).

Пункты 1–6 и 8 стоят так сейчас. Порядок «окружение, `client.global`, файл, `request.variables`» совпадает с JetBrains.

Без выбранного окружения:

1. `client.global`;
2. `@var` файла;
3. `$shared` приватного файла;
4. `$shared` публичного файла;
5. `request.variables`;
6. динамические.

Этот порядок наш, JetBrains его не описывает. Пункты 1–4 и 6 стоят так сейчас, `request.variables` встаёт последним перед динамическими, как и в случае с окружением. Переменные запроса живут только до конца этого запроса и не сохраняются в истории.

Change `http-import-run` идёт следующим и добавляет над всеми слоями переопределения `(@имя=значение)` из строки `run` (его design.md, раздел про `RunInput`). В этом change такого слоя нет.

Следствие порядка: скрипт не перекрывает переменную, которая уже есть в окружении, `$shared`, `client.global` или файле. Так у JetBrains, и в документацию OpenIDEA это нужно написать явно.

### 4. Движок и API (`script.rs`)

```rust
pub struct PreRequestOutcome {
    pub request_vars: HashMap<String, String>,
    pub globals: GlobalsDelta,
    pub logs: Vec<String>,
}

/// Err: текст ошибки с префиксом `pre-request script:` и логами, записанными до неё.
pub fn run_pre_request(
    scripts: &[Script],
    view: &RequestView,          // метод, сырой URL, заголовки, сырое тело
    resolver: &Resolver<'_>,     // для tryGetSubstituted и environment.get
    globals: &HashMap<String, String>,
    base_dir: Option<&Path>,
) -> Result<PreRequestOutcome, String>;
```

- Как у обработчиков ответа: на каждый скрипт отдельный runtime, и лимиты `HANDLER_BUDGET` 500 мс, `HANDLER_MEMORY` 64 МБ (куча QuickJS), `HANDLER_STACK` 1 МБ действуют на каждый скрипт отдельно (решение 14). В 500 мс скрипта входит чтение его файла `< путь` (`load_pre_scripts` ставит дедлайн до чтения и передаёт остаток в `ScriptSource.remaining`). Нативная работа вне кучи QuickJS считается в `budget::Budget` (`MAX_BYTES` 64 МБ), один бюджет на подготовку запроса со всеми скриптами: исходники скриптов, снимок запроса, `request.variables` и `client.global`; `crypto` и `tryGetSubstituted()` берут место из остатка на время вызова (`Budget::temporary`). Тексты ошибок: «pre-request script: timed out after 500 ms», «pre-request script: out of memory (64 MB JavaScript heap limit)», «pre-request script: out of memory (64 MB native work limit)», «pre-request script: out of memory loading sources». Скрипты одного запроса выполняются по порядку. `request.variables` и изменения `client.global` после скрипта передаются следующему через прелюдию, как `globals` между обработчиками в `run_handlers`.
- Метод, URL, заголовки и `body.getRaw()` передаются JSON-прелюдией.
- `client.log` и `console.log` — нативные функции: строка сразу уходит в Rust-буфер скрипта, а не в JS-массив `__logs`. Прерывание по таймауту в QuickJS не ловится (`JS_ThrowInterrupted` ставит uncatchable error), поэтому `__finish` не выполнится и массив из JS не прочитать; при нехватке памяти читать JS-объекты тоже ненадёжно. Буфер в Rust переживает оба случая без исполнения JS (решение 9). Обработчики ответа в этом change пишут логи по-старому.
- Interrupt handler runtime проверяет и дедлайн, и `CancellationToken` запуска: Stop во время скрипта прерывает его сразу, не дожидаясь 500 мс.
- `request.variables.get` и `request.environment.get` возвращают `null`, если переменной нет. `request.environment.get(name)` читает только выбранное окружение (приватное, затем публичное) и `$shared`; `client.global`, `@var` файла, `request.variables` и переопределения `run` ему не видны. Без выбранного окружения он видит только `$shared` (решение 19). Файлы окружений ищутся так же, как для подстановки: в шаге `run` от файла запуска (`env_file` из change `http-import-run`).
- `request.variables`: `set`, `get`, `isEmpty`, `clear`, `clearAll`. `set` приводит значение к строке тем же `__stringify`, что и `client.global.set`, массив отклоняет ошибкой (решение 6).
- `request.headers.all()` возвращает массив заголовков, `findByName(name)` — первый заголовок без учёта регистра или `null` (решения 6 и 11). У заголовка `name`, `getRawValue()` и `tryGetSubstitutedValue()`.
- `tryGetSubstituted()`, `tryGetSubstitutedValue()` и `request.environment.get()` — нативные функции rquickjs: подставляют текущие переменные по полному порядку из раздела 3, включая уже заданные скриптом и переопределения `run`. Неизвестные `{{…}}` остаются как есть.
- `tryGetSubstituted()` и `tryGetSubstitutedValue()` возвращают то, что уйдёт на сервер, по тем же правилам, что `exec::prepare` (решение 17): тело `application/x-www-form-urlencoded` склеено и закодировано как в `form_parts`, части `multipart/*` склеены через CRLF, остальные строки — через `\n`, части `< ./file` вставлены содержимым файла (не UTF-8 заменяется на U+FFFD, подпись бинарного тела этим способом не посчитать). `Authorization: Basic user password` возвращается уже закодированным в Base64, как его отправит `basic_credentials`.
- Динамические переменные (`{{$uuid}}`, `{{$random.*}}`, `{{$timestamp}}`, `{{$isoTimestamp}}`, `{{$randomInt}}`) фиксируются один раз на запуск запроса (решение 16). Сейчас `dynamic()` в `env.rs` создаёт новое значение при каждом обращении, и подпись скрипта по `tryGetSubstituted()` разошлась бы с телом, которое уйдёт. `Resolver` получает кэш на время подготовки: первое обращение к имени создаёт значение, следующие берут его же, и в скрипте, и в подстановке запроса.
- `crypto.*` — нативные функции на RustCrypto `sha1`, `sha2`, `md-5`, `hmac` и `base64`: SHA-1, SHA-256, SHA-384, SHA-512 и MD5 для хеша и HMAC (решение 4). Билдер копит ключ и данные в JS-объекте, `digest()` вызывает Rust один раз. Сигнатуры методов — как в разделе «Сверка» выше. `urlSafe` по умолчанию `false`. `encoding` принимает только `UTF-8` и `UTF8` без учёта регистра, иначе ошибка с именем кодировки (решение 5). `crypto` объявляется только в прелюдии скрипта перед запросом, в обработчиках ответа его нет.
- `client.test`, `client.assert`, `crypto.subtle`, `crypto.hmac.sha3`, `jwt`, `client.global.headers`, `client.variables`, `sleep`, `setTimeout`, `clearTimeout`, `request.iteration`, `request.templateValue` бросают ошибку «<имя> is not supported in pre-request scripts» (решение 8). Объекты (`crypto.subtle`, `jwt`, `client.global.headers`, `client.variables`) — заглушки, у которых любое свойство или вызов бросает эту ошибку.
- `$uuid`, `$env` и `$random` — глобальные свойства с геттером, который бросает ошибку (решение 12). Для `$uuid` текст «$uuid is not supported in pre-request scripts; use {{$uuid}} in the request»: подстановка `{{$uuid}}` в запросе у нас есть (`env.rs::dynamic`). Для `$env` текст «$env is not supported in pre-request scripts» без подсказки: подстановки `{{$env.X}}` у нас нет (grep по `crates/ide-http/src` и `docs/en/guide/http-client.mdx` пуст). Для `$random` текст «$random is not supported in pre-request scripts» без подсказки: подстановка у нас есть только для части `{{$random.*}}` (`$random.uuid`, `$random.integer`), и подсказка вводила бы в заблуждение для остальных. Геттер срабатывает уже на обращении к `$env` и `$random`, поэтому `$env.USER` и `$random.uuid` падают с той же ошибкой. Остальные динамические переменные (`$isoTimestamp`, `$timestamp`, `$randomInt`) как переменные JS не объявлены и падают с ReferenceError движка.
- `await` на верхнем уровне проверяем до выполнения (решение 13). Скрипт сначала компилируется. Если QuickJS отвечает синтаксической ошибкой, а в тексте скрипта вне строковых литералов и комментариев есть слово `await`, отдаём «await is not supported in pre-request scripts», к ней в скобках сообщение движка. Остальные синтаксические ошибки отдаём от движка как есть. Парсер JavaScript не пишем: сканер пропускает `'…'`, `"…"`, шаблонную строку `` `…` `` целиком, включая `${…}`, `//` и `/* */`.
- Задачи promise (решение 22). После `eval` скрипт крутит `execute_pending_job()`, пока очередь не опустеет или не сработает прерывание (дедлайн 500 мс, `CancellationToken`, `client.exit()`, нехватка нативного бюджета): задачи идут в тех же лимитах, что и код скрипта. Отказы promise ловит `set_host_promise_rejection_tracker`: необработанный кладётся в карту, а когда позже появляется обработчик (`handled`), убирается из неё. Если после очереди в карте остался отказ, он бросается как исключение скрипта, с теми же текстом и логами. `client.exit()` из задачи — успешное завершение, оставшиеся задачи не выполняются. Если значение последнего выражения — promise в состоянии pending, ошибка «pre-request script: promise is still pending». Незавершённый promise, который не стоит последним выражением, не обнаруживается: скрипт завершается успешно. `await` на верхнем уровне по-прежнему отклоняется до выполнения (решение 13).
- `client.exit()` останавливает текущий скрипт, следующие скрипты этого запроса выполняются, запрос уходит с тем, что скрипты успели задать (решение 1). Флаг выхода живёт в runtime скрипта, а runtime у каждого скрипта свой, поэтому перед следующим скриптом флаг сброшен.

### 5. Подготовка и отправка (`lib.rs`, `exec.rs`)

Подготовка со скриптами выполняется в `blocking(...)` (`spawn_blocking`): `http_execute` (`ops/http.rs`) и MCP (`mcp/http.rs`, вызов `prepare_run`) сейчас готовят запрос синхронно внутри async-команды, а скрипт может занять до 500 мс на каждый блок. Stop отменяет `CancellationToken`, interrupt handler прерывает скрипт, запрос не уходит.

1. `prepare_unchecked` разбирает запрос и загружает окружения.
2. Файлы `< script.js` проверяются в `prepare_unchecked`, поэтому проверка общая для запуска, MCP и «Convert to cURL and Copy» (`curl` идёт через `prepare`, а `prepare_run` его не вызывает; проверка `> file.js` сейчас живёт только в `prepare_run`). Проверка через `outside_project`, который отсутствующий файл тоже считает внешним, поэтому сообщение одно: «pre-request script file `…` is outside the project or not found». По тексту ошибки нельзя узнать, есть ли файл вне проекта.
3. `run_pre_request` выполняется на копии `globals`.
4. Ошибка или превышение лимита: `IdeError::invalid("pre-request script: …")`, в тексте после сообщения идут строки `client.log` и `console.log` из Rust-буфера, записанные до ошибки, по одной на строку. Так же при таймауте (`pre-request script: timed out after 500 ms`) и нехватке памяти (`pre-request script: out of memory`): буфер собран до прерывания. Запрос не отправляется, `HttpExchange` не создаётся, в историю ничего не пишется. Сообщение показывается там же, где ошибка недостающей переменной (решение 9).
5. `exec::prepare` подставляет переменные с новым слоем `request_vars`. Папка для относительных путей одна на подготовку: `base_dir = file_dir.or(root)`. Ей пользуются и `< script.js`, и `tryGetSubstituted()`, и части тела `< ./file` при отправке, поэтому у несохранённого буфера (без `RunInput.file`) все они считаются от корня проекта, и превью тела в скрипте совпадает с отправленным телом.
6. В `PreparedRun` добавить `pre_globals: GlobalsDelta` и `pre_result: Option<HttpPreScriptResult>`, где `HttpPreScriptResult { logs: Vec<String> }`. Поля `error` и `tests` в нём нет: при ошибке обмена нет, а тестов перед запросом не бывает.
7. `execute_prepared` запускает обработчики ответа на `globals` с уже применённой `pre_globals`, возвращает объединённую дельту и кладёт `pre_result` в `HttpExchange.pre_script`.

Скрипт выполняется на этапе подготовки, поэтому MCP показывает пользователю на подтверждение уже подписанный запрос. Если пользователь отклонил запрос, `pre_globals` никуда не применяется.

### 6. Интерфейс и MCP

- `HttpExchange.pre_script: Option<HttpPreScriptResult>` (`history.rs`) с `#[serde(default, skip_serializing_if = "Option::is_none")]`, как у `script`. История пишет `HttpExchange` на диск целиком (`History::add`, `serde_json::to_string`), поэтому логи скрипта перед запросом сохраняются так же, как логи обработчиков ответа в `script`: всё, что пользователь вывел через `client.log`, лежит в файле истории (права 0600). Запись, сохранённая до этого change, читается с `pre_script: None`; на это нужен тест. `pnpm gen:bindings`, в TypeScript поле `preScript`.
- `pre_script` есть у каждого запроса, у которого есть хотя бы один скрипт перед запросом, даже пустой: так же `script` есть у запроса с пустым `> {% %}`.
- Вкладка **Tests** появляется, если есть `script` или `pre_script`. Секция «Pre-request script» с логами скриптов стоит над результатами обработчиков ответа и показывается, только если логи есть. Ошибки в секции нет: при ошибке скрипта ответа нет. Если на вкладке нет ни логов скрипта, ни результатов обработчиков, она показывает существующее пустое состояние «No tests», как сейчас у пустого `> {% %}`. Строки в `en.json` и `zh.json` (решение 10).
- MCP-инструмент `http_run_request` возвращает поле `preScript` (`{ "logs": [...] }` или `null`), в camelCase, как `statusText`, `totalMs` и `bodyTruncated`. Поле добавляется и в схему `.output(json!…)` инструмента. Скрипт выполняется до подтверждения. Если у запроса есть скрипт перед запросом, любая ошибка `prepare_run`, кроме отмены, заменяется в `mcp/http.rs` на `IdeError::invalid("Could not prepare the request with a pre-request script; run it in the IDE to see why")`: агент не получает ни текста ошибки, ни логов, подтверждение не показывается. Запрос без скрипта отдаёт ошибки подготовки как есть. Логи агент получает только в `preScript.logs` после того, как пользователь подтвердил запрос (решение 15). Поля с выводом обработчиков ответа в ответе инструмента сейчас нет (в `crates/ide-host/src/mcp/http.rs` слова `script` нет, проверили grep 12.12.2026), и этот change его не добавляет. `docs/en/guide/mcp.mdx` и `docs/zh/guide/mcp.mdx` описывают новое поле.
- Позиции запросов в редакторе. `requestsField` (`editor.tsx`) после правки только сдвигает маркеры гаттера и помечает записи `stale`: индексы запросов по сдвинутым маркерам уже могут не совпадать с текстом (вставили запрос выше, разделили блок). `requestAtCaret` на устаревших записях возвращает `null`, клик по устаревшему маркеру ничего не запускает. `refreshForAction` перед ⌘Enter и «Convert to cURL and Copy» разбирает файл заново и возвращает `false`, если документ изменился за время разбора: действие тогда ничего не отправляет и не копирует. Иначе запрос мог бы уйти по индексу из старого текста вместе с новым текстом файла, то есть не тот, на котором стоит каретка.
- Подсветка: содержимое `< {% … %}` подсвечивается так же, как сейчас у `> {% … %}`: токеном `comment`, а `%}` — `meta` (`language.ts`, состояние `handler`). В преамбуле нужно новое состояние «внутри `< {%`»: сейчас строка блока, которая начинается с `/` или `{{`, в преамбуле становится адресом запроса. Настоящая подсветка JavaScript для обоих блоков — отдельный change.

### 7. Безопасность

- `< script.js` вне проекта не выполняется, как и `> file.js`. У JetBrains такого ограничения нет: там можно указать абсолютный путь и `{{$projectRoot}}` (решение 7).
- Скрипт видит приватные переменные окружения через `request.environment.get`. Это нужно для подписи, и документация говорит об этом явно.
- Сети, файлов и `import` у скрипта нет.
- MCP: скрипт выполняется до диалога подтверждения. Агент может сам положить в проект `.http` со скриптом `client.log(request.environment.get("api_secret"))`, и логи до подтверждения отдали бы ему секрет без ведома пользователя. Через текст ошибки секрет уходит так же: `throw new Error(request.environment.get("api_secret"))`, или переменная, которую задал скрипт, попадает в сообщение более поздней ошибки подготовки. Поэтому до подтверждения агент не получает никакого текста, который произвёл скрипт: для запроса со скриптом любая ошибка подготовки приходит фиксированным сообщением, а логи — только после подтверждения (решение 15).

### 8. Пересечение с `http-import-run`

Оба change правят одни и те же места `crates/ide-http`:

- разбор преамбулы в `parse.rs`: мы добавляем блоки `< {% … %}` и `< путь`, `http-import-run` — строки `import` и `run`;
- `Resolver` в `env.rs`: мы добавляем слой `request.variables`, `http-import-run` — слой переопределений и выбор файла окружения;
- `RunInput` и подготовку запроса в `lib.rs`: `http-import-run` добавляет в `RunInput` поля `overrides` и `env_file`, мы полей `RunInput` не добавляем, но меняем `prepare_unchecked`, который его читает, и `PreparedRun`.

Порядок apply решён: сначала `http-pre-request-scripts`, потом `http-import-run`. Этот change старше (создан 11.12.2026, уже закоммичен в `fork-tooling`), а design `http-import-run` рассчитан на то, что `request.variables` появится раньше.

## Крайние случаи

- Несколько скриптов над одним запросом: выполняются сверху вниз, второй видит переменные первого. Документация JetBrains про несколько скриптов над одним запросом не пишет, это наше поведение.
- Скрипт задал переменную, которая есть и в окружении: по порядку из пункта 3 побеждает окружение.
- `{{var}}` в пути `< {{dir}}/sign.js`: считается вне проекта, как и для `> file.js`.
- Несохранённый файл: у него нет своей папки, `< script.js`, `< ./file` в теле и `tryGetSubstituted()` считают пути от корня проекта (раздел 5, пункт 5).
- Run All: скрипт каждого запроса выполняется перед этим запросом, `client.global` из него видят следующие запросы.
- Скрипт не задал переменную, которую использует запрос: обычная ошибка недостающей переменной.
- Пустой `< {% %}`: ничего не выполняет, но считается скриптом. Вкладка **Tests** появляется с пустым состоянием «No tests», как у пустого `> {% %}`; секции «Pre-request script» нет, потому что логов нет.
- MCP и метка времени: скрипт считает `Date.now()` до диалога подтверждения. Если пользователь подтверждает дольше, чем допускает сервер (у бирж `recvWindow` около 5 с), сервер отклонит подпись. Пишем об этом в `mcp.mdx`. В Brave mode диалога нет, и задержки нет.

## Принятые решения

Решения по вопросам, где документация JetBrains молчит или расходится с нашим кодом. Номера используются в ссылках выше.

1. `client.exit()` в скрипте перед запросом останавливает только этот скрипт: следующие скрипты того же запроса выполняются, запрос уходит с тем, что скрипты успели задать. Так `exit()` ведёт себя и в обработчиках ответа: `run_handlers` после `exit()` в одном обработчике запускает следующий.
2. «Convert to cURL and Copy» выполняет скрипт, чтобы в команде была подпись, а изменения `client.global` отбрасывает: копирование не должно менять состояние сессии.
3. Весь change — один PR: скрипты без `crypto` подписывать нечем, а `crypto` без скриптов негде вызвать.
4. `crypto` и `crypto.hmac` дают SHA-1, SHA-256, SHA-384, SHA-512 и MD5. Документация JetBrains словами называет SHA-1, SHA-256, SHA-512 и MD5 (HTTP Client variables), в примерах Crypto API reference есть `sha256`, `hmac.sha256`, `hmac.sha512` и `hmac.sha3`. Там же: «The HTTP Client supports HMAC with the SHA-2 and SHA-3 algorithm families. To use SHA-2 algorithms, you can call dedicated methods such as `crypto.hmac.sha256()` or `crypto.hmac.sha512()`». Значит, `hmac.sha384` документация покрывает косвенно, через семейство SHA-2. Хеш `sha384`, `hmac.sha1` и `hmac.md5` в документации не названы, их мы берём из стабов httpyac; с живым клиентом JetBrains не сверяли. Полный набор оставляем: HMAC-SHA1 нужен старым API (OAuth 1.0, AWS Signature v2), а крейты уже есть в `Cargo.lock`.
5. `encoding` принимает только UTF-8, на другое значение — ошибка с именем кодировки. Какие имена понимает JetBrains, мы не знаем, а тихо посчитать подпись не в той кодировке хуже, чем упасть.
6. `findByName` возвращает объект заголовка (`name`, `getRawValue()`, `tryGetSubstitutedValue()`) или `null`. Это решение OpenIDEA, а не API JetBrains: таблица Request properties пишет «retrieves the value of the header», и это читается и как строка, и как объект. Мы взяли объект, как в стабах httpyac и как у элементов `all()`; с живым клиентом JetBrains не сверяли. У `request.variables` есть `isEmpty/clear/clearAll`. Не-строку приводим к строке, как `client.global.set`. Массив отклоняем ошибкой «collections are not supported»: JetBrains отправил бы по запросу на каждый элемент, а молча отправить один запрос со строкой массива — значит сделать не то, что ждёт пользователь.
7. Скрипт по пути вне проекта и с `{{…}}` в пути не выполняется, как `> file.js`: это защищает от чужого `.http`-файла, который запускает скрипт из домашней папки. `{{$projectRoot}}` делаем отдельным change сразу для `<` и `>`.
8. API JetBrains из «Вне объёма» proposal.md при вызове бросают «… is not supported in pre-request scripts»: без ошибки `client.global.headers.set` отработал бы молча, а заголовок не ушёл бы. Сами API — отдельными changes.
9. Если скрипт бросил исключение или превысил лимит, запрос не отправляется: запрос без подписи или с недосчитанной подписью сервер всё равно отклонит, а ошибку скрипта проще увидеть до отправки. Обмена при этом нет и записи в истории тоже, поэтому логи, записанные до ошибки, идут в текст ошибки: без них не понять, до какого места скрипт дошёл. Чтобы логи были и при таймауте и нехватке памяти, `client.log` пишет в Rust-буфер нативной функцией: читать JS-массив после прерывания нельзя, `__finish` не выполнится.
10. Секция вывода называется «Pre-request script». Название секции — часть нашего интерфейса, а не синтаксис `.http`, поэтому копировать подпись вкладки JetBrains не нужно. Секция лежит во вкладке **Tests** рядом с выводом обработчиков ответа (в документации раздел Response handlers) и называется теми же словами, что и сама возможность. Раскладку не меняем: отдельной вкладки нет.
11. `findByName` ищет без учёта регистра: имена заголовков HTTP регистронезависимы, и `response.headers.valueOf` у нас ищет так же.
12. `$uuid`, `$env` и `$random` (с любым `$random.*`) как переменные JavaScript в скрипте бросают «… is not supported in pre-request scripts». Это самые частые динамические переменные в примерах JetBrains, и без понятной ошибки пользователь получил бы ReferenceError без объяснения. Для `$uuid` ошибка подсказывает `{{$uuid}}`, потому что такая подстановка у нас работает. `$isoTimestamp`, `$timestamp` и `$randomInt` остаются на ReferenceError движка.
13. `await` на верхнем уровне даёт «await is not supported in pre-request scripts», как `sleep`: `await sleep(100)` есть в примерах JetBrains, и голая синтаксическая ошибка QuickJS не объясняет, в чём дело. Проверка только по тексту, без парсера JavaScript, поэтому есть известное ограничение. Слово `await` внутри регулярного выражения или внутри `${…}` шаблонной строки сканер считает кодом. Сканер пропускает шаблонную строку целиком, поэтому `await` внутри `${…}` не находит. Слово `await` внутри регулярного выражения сканер считает кодом. Если в скрипте другая синтаксическая ошибка и при этом `await` стоит внутри `async`-функции, пользователь увидит сообщение про `await`; к нему приложен текст ошибки движка, так что настоящую причину видно. `await(x)` в нестрогом режиме компилируется как вызов функции `await`: проверки не будет, код до вызова выполнится, и скрипт упадёт с ReferenceError движка. Принимаем: проверка срабатывает только на скрипт, который и так не компилируется, и не мешает рабочим скриптам.
14. Лимиты 500 мс и 64 МБ кучи JavaScript действуют на каждый скрипт отдельно, как сейчас на каждый обработчик ответа. Так поведение скриптов перед запросом и после совпадает, и код движка не раздваивается. Нативная работа (чтение файлов, `crypto`, подстановка) идёт мимо кучи QuickJS, поэтому её считаем отдельным бюджетом 64 МБ на подготовку запроса: иначе скрипт мог бы обойти лимит памяти через `tryGetSubstituted()` большого тела или `crypto` в цикле.
15. Для запроса со скриптом MCP до подтверждения отдаёт агенту на любую ошибку подготовки только «Could not prepare the request with a pre-request script; run it in the IDE to see why»: ни текста ошибки, ни логов. Логи — в `preScript.logs` после подтверждения. Скрипт выполняется до диалога, а `throw` может отдать значение из приватного окружения (`throw new Error(request.environment.get("token"))`), и переменная скрипта может попасть в текст более поздней ошибки подготовки. Первая строка ошибки скрипта, которую мы отдавали агенту раньше, этот путь не закрывала. Полную ошибку пользователь видит, запустив запрос в IDE; поэтому сообщение и подсказывает это сделать (раздел 7).
16. Значения динамических переменных фиксируются один раз на запуск запроса: подпись скрипта должна совпасть с тем, что уйдёт. Это меняет и запросы без скриптов: два `{{$uuid}}` в одном запросе дадут одно значение. Как с этим у JetBrains, документация не пишет.
17. `tryGetSubstituted()` и `tryGetSubstitutedValue()` возвращают значение в том виде, в каком оно уйдёт на сервер, включая склейку тела и Base64 у `Authorization: Basic`. Подпись считают от отправляемых байтов; значение «как написано, но с переменными» для Basic не совпало бы с отправленным заголовком.
18. Комментарии между скриптом и строкой запроса разрешаем: в преамбуле они уже допустимы между `###`, `# @name` и строкой запроса, а в примерах JetBrains есть только пустые строки.
19. `request.environment.get(name)` читает только выбранное окружение и `$shared`, по формулировке JetBrains «environment variable». Остальные области для скрипта доступны через `tryGetSubstituted()`.
20. Скрипты блока принадлежат запросу блока, даже если стоят выше директив `run` из change `http-import-run`; `run` скриптов не получает. Скрипт в блоке без строки запроса — ошибка разбора: молча пропустить его значит не выполнить подпись, которую пользователь написал. ⌘Enter на строках такого скрипта находит запрос блока, а не `run`: скрипт выполнится именно перед ним.
21. Неоднозначный `%}` в блоке `< {%` — ошибка разбора всего файла, а не попытка угадать границу. Разбор закрывает блок на первом `%}` (комментарий к `inline_end` ссылается на IntelliJ IDEA, с живым клиентом не сверяли); если первый `%}` стоит в строке, регулярном выражении или комментарии JavaScript, остаток скрипта ушёл бы на сервер строкой запроса, заголовком или телом.

22. Задачи promise скрипта выполняем до конца в его же лимитах. Иначе `client.global.set` в `.then` или после `await` внутри async-функции молча терялся бы, а исключение async-функции не останавливало бы запрос, хотя синхронный `throw` останавливает. Отказ считаем ошибкой, только если он не обработан к концу очереди: `catch`, добавленный в более поздней задаче, — обычный код. Незавершённый promise последним выражением — ошибка, потому что скрипт явно ждал результат, а дождаться его негде: таймеров и сети у скрипта нет. Незавершённый promise в другом месте не ищем: для этого пришлось бы отслеживать все promise скрипта.

## Открытые вопросы

Нет.
