## Как сейчас работают скрипты в HTTP-клиенте

Номера строк указаны по ветке `main` (совпадает с upstream). В `fork-tooling` этого кода ещё нет: обработчики ответа влились в `main` после того, как ветка ответвилась. Реализацию делаем в ветке от `main`.

1. Разбор. `crates/ide-http/src/parse.rs`: блоки делятся по `###`, преамбула пропускает комментарии, `# @name` и `@var` до строки запроса. После строки запроса `body_and_handlers` (строка 241) собирает тело и обработчики ответа: `> {% … %}` и `> file.js` становятся `ResponseHandler::{Inline, File}` (строка 50) в `RawRequest` (строка 57).
2. Переменные. `crates/ide-http/src/env.rs`: `Resolver { file_vars, env, globals, env_first }` (строка 287). `lookup` (строка 297) ищет окружение → `client.global` → `@var` файла, без окружения `client.global` → файл → окружение, и только потом `dynamic()` (строка 255).
3. Подготовка. `crates/ide-http/src/exec.rs::prepare` (строка 79) подставляет переменные. `crates/ide-http/src/lib.rs::prepare_run` (строка 126) проверяет, что `> file.js` лежит внутри проекта (`outside_project`, строка 154), и возвращает `PreparedRun` (строка 45).
4. Отправка. `execute_prepared` отправляет запрос и вызывает `script::run_handlers` (`crates/ide-http/src/script.rs`, строка 72) на копии `globals`. Изменения возвращаются как `GlobalsDelta` (строка 46), вызывающий применяет их к живой карте.
5. Движок. `script.rs`: rquickjs, на каждый обработчик отдельный runtime, лимиты `HANDLER_BUDGET` 500 мс, `HANDLER_MEMORY` 64 МБ, `HANDLER_STACK` 1 МБ (строки 20–23). Данные ответа передаются JSON-прелюдией, результат читается из `__result`.
6. Вывод. `HttpScriptResult { tests, logs, error }` (строка 37) лежит в `HttpExchange.script` (`crates/ide-http/src/history.rs`, строка 43). Вкладка **Tests** в `src/features/http-client/HttpClientView.tsx` (строки 172, 240, 287).
7. Вызывающие. Команда IDE `crates/ide-host/src/ops/http.rs` (строка 45, `ide_http::run`) и MCP-инструмент `crates/ide-host/src/mcp/http.rs` (строки 162 и 188: сначала `prepare_run`, пользователь подтверждает показанный запрос, потом `execute_prepared`). «Convert to cURL and Copy» идёт через `ide_http::curl` (`lib.rs`, строка 198), обработчики там не выполняются.

Где не хватает:

- `< {% … %}` в преамбуле не распознаётся вовсе: такие строки попадают в поиск строки запроса.
- После строки запроса `body_and_handlers` (строки 283–285) пропускает только первую строку `< {%`. Остальные строки многострочного блока уходят в тело.
- Документация (`docs/en/guide/http-client.mdx`, раздел «Not supported») прямо называет скрипты перед запросом и Crypto API неподдерживаемыми.

## Решение

### 1. Пример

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
- В преамбуле `< {%` открывает блок до `%}`, `< path` до строки запроса становится `Script::File`. Строки внутри блока не проверяются как строка запроса, `@var` или `# @name`.
- После строки запроса блок `< {% … %}` пропускается целиком, до `%}`. В тело он не попадает и не выполняется.
- `start_line` запроса не меняется: это строка запроса, а не начало скрипта.

### 3. Переменные (`env.rs`)

В `Resolver` добавить слой `request_vars: &HashMap<String, String>`. Порядок поиска: окружение → `client.global` → `@var` файла → `request.variables` → динамические (`$uuid`, `$timestamp` и другие). Без окружения: `client.global` → файл → `request.variables` → окружение → динамические. Переменные запроса живут только до конца этого запроса и не сохраняются в истории.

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
- `tryGetSubstituted()` и `request.environment.get()` — нативные функции rquickjs: подставляют текущие переменные, включая уже заданные скриптом.
- `crypto.*` — нативные функции на RustCrypto `sha2`, `hmac` и `base64`. Билдер копит ключ и данные в JS-объекте, `digest()` вызывает Rust один раз.
- `client.test`, `client.assert`, `crypto.subtle`, `jwt`, `crypto.hmac.sha3` бросают ошибку «… is not supported in pre-request scripts».
- `client.exit()` останавливает скрипт, запрос уходит с тем, что скрипт успел задать.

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
- Вкладка **Tests** появляется, если есть `script` или `pre_script`. Секция «Before request» с логами и ошибкой скрипта стоит над результатами обработчиков ответа. Строки в `en.json` и `zh.json`.
- MCP-инструмент HTTP-клиента возвращает `pre_script` рядом с `script`.
- Подсветка: содержимое `< {% … %}` подсвечивается как JavaScript, как у `> {% … %}`.

### 7. Безопасность

- `< script.js` вне проекта не выполняется, как и `> file.js`.
- Скрипт видит приватные переменные окружения через `request.environment.get`. Это нужно для подписи, и документация говорит об этом явно.
- Сети, файлов и `import` у скрипта нет.

## Крайние случаи

- Несколько скриптов над одним запросом: выполняются сверху вниз, второй видит переменные первого.
- Скрипт задал переменную, которая есть и в окружении: по порядку из пункта 3 побеждает окружение. См. открытый вопрос 1.
- `{{var}}` в пути `< {{dir}}/sign.js`: считается вне проекта, как и для `> file.js`.
- Run All: скрипт каждого запроса выполняется перед этим запросом, `client.global` из него видят следующие запросы.
- Скрипт не задал переменную, которую использует запрос: обычная ошибка недостающей переменной.
- Пустой `< {% %}`: ничего не делает, вкладка **Tests** не появляется.

## Открытые вопросы

1. Порядок переменных. Оставить `request.variables` слабее окружения и файла или сделать сильнее, чтобы скрипт всегда мог переопределить значение? Предложение: слабее, как в формате `.http`. Решить для OpenIDEA.
2. «Convert to cURL and Copy». Предложение: выполнять скрипт, чтобы подпись была в команде, а изменения `client.global` отбрасывать.
3. `client.exit()` в скрипте перед запросом. Предложение: останавливает скрипт, запрос уходит. Альтернатива: отменяет запрос.
4. Один PR или два: `feat(http-client): run pre-request scripts` и отдельно `feat(http-client): crypto API for scripts`.
