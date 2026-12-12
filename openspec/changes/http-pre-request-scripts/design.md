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

- Блок `< {% … %}` и строка `< путь` над строкой запроса, между ними могут быть пустые строки. Скрипт может стоять в начале файла без `###`.
- Порядок переменных: окружение, `client.global`, `@`-переменные файла, `request.variables` («if variable names conflict, the value of the variable higher on the list will be used», страница HTTP Client variables). Переменные запроса видны только в запросе под скриптом.
- `request.variables.get(name)` и `request.environment.get(name)` возвращают `null`, если переменной нет.
- `request.headers` — два метода, `all()` и `findByName(name)`. У заголовка есть `name`, `getRawValue()` и `tryGetSubstitutedValue()`.
- `request.url` и `request.body` — `getRaw()` и `tryGetSubstituted()`; `request.method` — строка.
- `crypto`: `updateWithText(text, encoding)` с UTF-8 по умолчанию, `updateWithHex(hex)`, `updateWithBase64(base64, urlSafe)`, `withTextSecret(secret, encoding)`, `withHexSecret(hex)`, `withBase64Secret(base64, urlSafe)`, `digest().toHex()`, `digest().toBase64(urlSafe)`. Названы `crypto.sha256()`, `crypto.hmac.sha256()`, `crypto.hmac.sha512()`, `crypto.hmac.sha3('512')`; хеш-функции перечислены словами: SHA-1, SHA-256, SHA-512, MD5.
- `client.global.set/get/isEmpty/clear/clearAll`, `client.log`.

Документация молчит, решили сами (раздел «Принятые решения» ниже):

- что происходит с запросом при ошибке скрипта;
- что делает `client.exit()` в скрипте перед запросом: страница HTTP Client reference пишет только «Terminates execution of the response handler script»;
- выполняется ли скрипт при «Convert to cURL and Copy»;
- что возвращает `findByName`: заголовок или его значение. Таблица пишет «retrieves the value of the header»;
- какие ещё алгоритмы есть у `crypto` и `crypto.hmac`, какие значения принимает `encoding`;
- порядок переменных без выбранного окружения. Сейчас он такой, как в пункте 2 выше, и мы его не меняем.

Сверили также с копией JavaScript-стабов JetBrains в httpyac ([http-client.common.ts](https://github.com/AnWeber/httpyac/blob/main/src/plugins/intellij/api/stubs/http-client.common.ts), [http-client.pre-request.ts](https://github.com/AnWeber/httpyac/blob/main/src/plugins/intellij/api/stubs/http-client.pre-request.ts), [http-client.crypto.ts](https://github.com/AnWeber/httpyac/blob/main/src/plugins/intellij/api/stubs/http-client.crypto.ts)). Это сторонний проект, поэтому стабы — подсказка, а не источник требований: по ним мы выбирали, где документация молчит. По ним `findByName` возвращает заголовок или `null`, у `request.variables` есть ещё `isEmpty/clear/clearAll`, а `crypto` и `crypto.hmac` дают `sha1`, `sha256`, `sha384`, `sha512` и `md5`. С настоящим HTTP Client JetBrains это не сверяли.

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
- В преамбуле `< {%` открывает блок до `%}`, `< path` до строки запроса становится `Script::File`. Строки внутри блока не проверяются как строка запроса, `@var` или `# @name`. Пустые строки и комментарии между скриптом и строкой запроса допускаются, как в примерах JetBrains.
- После строки запроса блок `< {% … %}` пропускается целиком, до `%}`. В тело он не попадает и не выполняется.
- `start_line` запроса не меняется: это строка запроса, а не начало скрипта.

### 3. Переменные (`env.rs`)

В `Resolver` добавить слой `request_vars: &HashMap<String, String>`. С выбранным окружением порядок такой, как у JetBrains: окружение, `client.global`, `@var` файла, `request.variables`, затем динамические (`$uuid`, `$timestamp` и другие). Без окружения порядок наш, JetBrains его не описывает: `client.global`, файл, `request.variables`, общие переменные окружений, динамические. Переменные запроса живут только до конца этого запроса и не сохраняются в истории.

Следствие порядка: скрипт не перекрывает переменную, которая уже есть в окружении, `client.global` или файле. Так у JetBrains, и в документацию OpenIDEA это нужно написать явно.

### 4. Движок и API (`script.rs`)

```rust
pub struct PreRequestOutcome {
    pub request_vars: HashMap<String, String>,
    pub globals: GlobalsDelta,
    pub result: HttpScriptResult,
}

pub fn run_pre_request(
    scripts: &[Script],
    view: &RequestView,          // метод, сырой URL, заголовки, сырое тело
    resolver: &Resolver<'_>,     // для tryGetSubstituted и environment.get
    globals: &HashMap<String, String>,
    base_dir: Option<&Path>,
) -> PreRequestOutcome;
```

- Тот же runtime и те же лимиты, что у обработчиков. Скрипты одного запроса выполняются по порядку в одном runtime, `request.variables` общие.
- Метод, URL, заголовки и `body.getRaw()` передаются JSON-прелюдией.
- `request.variables.get` и `request.environment.get` возвращают `null`, если переменной нет.
- `request.variables`: `set`, `get`, `isEmpty`, `clear`, `clearAll`. `set` приводит значение к строке тем же `__stringify`, что и `client.global.set`, массив отклоняет ошибкой (решение 6).
- `request.headers.all()` возвращает массив заголовков, `findByName(name)` — первый заголовок без учёта регистра или `null` (решения 6 и 11). У заголовка `name`, `getRawValue()` и `tryGetSubstitutedValue()`.
- `tryGetSubstituted()`, `tryGetSubstitutedValue()` и `request.environment.get()` — нативные функции rquickjs: подставляют текущие переменные, включая уже заданные скриптом. Неизвестные `{{…}}` остаются как есть.
- `crypto.*` — нативные функции на RustCrypto `sha1`, `sha2`, `md-5`, `hmac` и `base64`: SHA-1, SHA-256, SHA-384, SHA-512 и MD5 для хеша и HMAC (решение 4). Билдер копит ключ и данные в JS-объекте, `digest()` вызывает Rust один раз. Сигнатуры методов — как в разделе «Сверка» выше. `urlSafe` по умолчанию `false`. `encoding` принимает только `UTF-8` и `UTF8` без учёта регистра, иначе ошибка с именем кодировки (решение 5).
- `client.test`, `client.assert`, `crypto.subtle`, `crypto.hmac.sha3`, `jwt`, `client.global.headers`, `client.variables`, `sleep`, `setTimeout`, `clearTimeout`, `request.iteration`, `request.templateValue` бросают ошибку «<имя> is not supported in pre-request scripts» (решение 8). Объекты (`crypto.subtle`, `jwt`, `client.global.headers`, `client.variables`) — заглушки, у которых любое свойство или вызов бросает эту ошибку.
- `$uuid`, `$env` и `$random` — глобальные свойства с геттером, который бросает ошибку (решение 12). Для `$uuid` текст «$uuid is not supported in pre-request scripts; use {{$uuid}} in the request»: подстановка `{{$uuid}}` в запросе у нас есть (`env.rs::dynamic`). Для `$env` текст «$env is not supported in pre-request scripts» без подсказки: подстановки `{{$env.X}}` у нас нет (grep по `crates/ide-http/src` и `docs/en/guide/http-client.mdx` пуст). Для `$random` текст «$random is not supported in pre-request scripts» без подсказки: подстановка у нас есть только для части `{{$random.*}}` (`$random.uuid`, `$random.integer`), и подсказка вводила бы в заблуждение для остальных. Геттер срабатывает уже на обращении к `$env` и `$random`, поэтому `$env.USER` и `$random.uuid` падают с той же ошибкой. Остальные динамические переменные (`$isoTimestamp`, `$timestamp`, `$randomInt`) как переменные JS не объявлены и падают с ReferenceError движка.
- `await` вне функции движок не принимает: `await sleep(100)` из примеров JetBrains даст синтаксическую ошибку QuickJS, а не «is not supported». Текст такой ошибки берём от движка как есть.
- `client.exit()` останавливает скрипт, запрос уходит с тем, что скрипт успел задать (решение 1).

### 5. Подготовка и отправка (`lib.rs`, `exec.rs`)

1. `prepare_unchecked` разбирает запрос и загружает окружения.
2. Файлы `< script.js` проверяются через `outside_project`, как `> file.js`. Ошибка: «pre-request script file `…` is outside the project».
3. `run_pre_request` выполняется на копии `globals`.
4. Ошибка или превышение лимита: `IdeError::invalid("pre-request script: …")`, запрос не отправляется. Сообщение показывается там же, где ошибка недостающей переменной.
5. `exec::prepare` подставляет переменные с новым слоем `request_vars`.
6. В `PreparedRun` добавить `pre_globals: GlobalsDelta` и `pre_result: Option<HttpScriptResult>`.
7. `execute_prepared` запускает обработчики ответа на `globals` с уже применённой `pre_globals`, возвращает объединённую дельту и кладёт `pre_result` в `HttpExchange.pre_script`.

Скрипт выполняется на этапе подготовки, поэтому MCP показывает пользователю на подтверждение уже подписанный запрос. Если пользователь отклонил запрос, `pre_globals` никуда не применяется.

### 6. Интерфейс и MCP

- `HttpExchange.pre_script: Option<HttpScriptResult>` (`history.rs`), `pnpm gen:bindings`.
- Вкладка **Tests** появляется, если есть `script` или `pre_script`. Секция «Pre-request handler» с логами и ошибкой скрипта стоит над результатами обработчиков ответа. Строки в `en.json` и `zh.json` (решение 10).
- MCP-инструмент HTTP-клиента возвращает `pre_script` рядом с `script`.
- Подсветка: содержимое `< {% … %}` подсвечивается как JavaScript, как у `> {% … %}`.

### 7. Безопасность

- `< script.js` вне проекта не выполняется, как и `> file.js`. У JetBrains такого ограничения нет: там можно указать абсолютный путь и `{{$projectRoot}}` (решение 7).
- Скрипт видит приватные переменные окружения через `request.environment.get`. Это нужно для подписи, и документация говорит об этом явно.
- Сети, файлов и `import` у скрипта нет.

## Крайние случаи

- Несколько скриптов над одним запросом: выполняются сверху вниз, второй видит переменные первого. Документация JetBrains про несколько скриптов над одним запросом не пишет, это наше поведение.
- Скрипт задал переменную, которая есть и в окружении: по порядку из пункта 3 побеждает окружение.
- `{{var}}` в пути `< {{dir}}/sign.js`: считается вне проекта, как и для `> file.js`.
- Run All: скрипт каждого запроса выполняется перед этим запросом, `client.global` из него видят следующие запросы.
- Скрипт не задал переменную, которую использует запрос: обычная ошибка недостающей переменной.
- Пустой `< {% %}`: ничего не делает, вкладка **Tests** не появляется.

## Принятые решения

Решения по вопросам, где документация JetBrains молчит или расходится с нашим кодом. Номера используются в ссылках выше.

1. `client.exit()` в скрипте перед запросом останавливает скрипт, запрос уходит с тем, что скрипт успел задать. Так `exit()` ведёт себя и в обработчике ответа: останавливает скрипт, а не всю работу с запросом.
2. «Convert to cURL and Copy» выполняет скрипт, чтобы в команде была подпись, а изменения `client.global` отбрасывает: копирование не должно менять состояние сессии.
3. Весь change — один PR: скрипты без `crypto` подписывать нечем, а `crypto` без скриптов негде вызвать.
4. `crypto` и `crypto.hmac` дают SHA-1, SHA-256, SHA-384, SHA-512 и MD5. Документация называет SHA-1, SHA-256, SHA-512 и MD5, стабы добавляют SHA-384 и HMAC с теми же алгоритмами. HMAC-SHA1 нужен старым API (OAuth 1.0, AWS Signature v2), а крейты уже есть в `Cargo.lock`.
5. `encoding` принимает только UTF-8, на другое значение — ошибка с именем кодировки. Какие имена понимает JetBrains, мы не знаем, а тихо посчитать подпись не в той кодировке хуже, чем упасть.
6. `findByName` возвращает заголовок или `null`, как в стабах и как у элементов `all()`. У `request.variables` есть `isEmpty/clear/clearAll`. Не-строку приводим к строке, как `client.global.set`. Массив отклоняем ошибкой «collections are not supported»: JetBrains отправил бы по запросу на каждый элемент, а молча отправить один запрос со строкой массива — значит сделать не то, что ждёт пользователь.
7. Скрипт по пути вне проекта и с `{{…}}` в пути не выполняется, как `> file.js`: это защищает от чужого `.http`-файла, который запускает скрипт из домашней папки. `{{$projectRoot}}` делаем отдельным change сразу для `<` и `>`.
8. API JetBrains из «Вне объёма» proposal.md при вызове бросают «… is not supported in pre-request scripts»: без ошибки `client.global.headers.set` отработал бы молча, а заголовок не ушёл бы. Сами API — отдельными changes.
9. Если скрипт бросил исключение или превысил лимит, запрос не отправляется: запрос без подписи или с недосчитанной подписью сервер всё равно отклонит, а ошибку скрипта проще увидеть до отправки.
10. Секция вывода называется «Pre-request handler», чтобы пользователи JetBrains узнали её по вкладке «Pre-request Handler». Раскладку не меняем: это секция вкладки **Tests**.
11. `findByName` ищет без учёта регистра: имена заголовков HTTP регистронезависимы, и `response.headers.valueOf` у нас ищет так же.
12. `$uuid`, `$env` и `$random` (с любым `$random.*`) как переменные JavaScript в скрипте бросают «… is not supported in pre-request scripts». Это самые частые динамические переменные в примерах JetBrains, и без понятной ошибки пользователь получил бы ReferenceError без объяснения. Для `$uuid` ошибка подсказывает `{{$uuid}}`, потому что такая подстановка у нас работает. `$isoTimestamp`, `$timestamp` и `$randomInt` остаются на ReferenceError движка.

## Открытые вопросы

Нет.
