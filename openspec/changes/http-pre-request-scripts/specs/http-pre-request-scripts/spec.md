# Spec Delta

## Purpose

Как HTTP-клиент OpenIDEA выполняет JavaScript перед отправкой запроса из `.http`-файла: чтобы посчитать подпись, метку времени или другое значение и подставить его в запрос.

## ADDED Requirements

### Requirement: Синтаксис скрипта перед запросом

Блок `< {% … %}` или строка `< путь` над строкой запроса SHALL считаться скриптом перед запросом: после `###` или, у первого запроса, с начала файла. Между скриптом и строкой запроса могут быть пустые строки и комментарии. Скриптов над одним запросом может быть несколько. Строки внутри блока не считаются строкой запроса, объявлением `@`-переменной или `# @name`.

#### Scenario: Многострочный блок над запросом

- **WHEN** над строкой `GET {{host}}/account` стоит блок `< {%` из пяти строк, закрытый `%}`
- **THEN** запрос распознаётся как `GET {{host}}/account`, а пять строк выполняются как скрипт

#### Scenario: Скрипт в начале файла и пустая строка

- **WHEN** файл начинается с `< scripts/sign.js`, затем идут пустая строка и `POST {{host}}/pets`, а `###` в файле нет
- **THEN** запрос распознаётся как `POST {{host}}/pets`, а `scripts/sign.js` выполняется перед ним

#### Scenario: Два скрипта

- **WHEN** над запросом стоят `< sign.js` и затем `< {% … %}`
- **THEN** сначала выполняется `sign.js`, затем блок

### Requirement: Блок скрипта после строки запроса

Блок `< {% … %}` после строки запроса SHALL пропускаться целиком, до `%}`. Его строки не входят в тело запроса и не выполняются.

#### Scenario: Многострочный блок в теле

- **WHEN** после строки `POST {{host}}/items` и пустой строки стоит блок `< {%` из трёх строк
- **THEN** ни одна строка блока не отправляется в теле запроса

### Requirement: Когда выполняется скрипт

Скрипты перед запросом SHALL выполняться перед каждой отправкой запроса: по кнопке запуска, при Run All и из MCP-инструмента HTTP-клиента. В MCP скрипт выполняется до того, как пользователю показывают запрос на подтверждение.

#### Scenario: Повторный запуск

- **WHEN** пользователь дважды запускает запрос со скриптом `request.variables.set("ts", Date.now().toString())`
- **THEN** каждый запрос уходит со своим значением `ts`

#### Scenario: Подтверждение в MCP

- **WHEN** агент запускает запрос со скриптом подписи через MCP
- **THEN** на подтверждение показывается запрос с уже подставленной подписью

### Requirement: Переменные запроса

`request.variables.set(name, value)` SHALL задавать переменную, которая подставляется в `{{name}}` этого запроса. `request.variables.get(name)` возвращает её или `null`, если её нет. `isEmpty()`, `clear(name)` и `clearAll()` проверяют, удаляют одну и удаляют все переменные запроса. Переменная живёт до конца отправки этого запроса, не видна другим запросам и не сохраняется в истории.

#### Scenario: Подпись в URL

- **WHEN** скрипт вызывает `request.variables.set("sig", "abc")`, а строка запроса `GET {{host}}/a?sig={{sig}}`
- **THEN** запрос уходит на `/a?sig=abc`

#### Scenario: Следующий запрос

- **WHEN** следующий запрос файла использует `{{sig}}`, и ни окружение, ни файл, ни его скрипт не задают `sig`
- **THEN** этот запрос не отправляется и показывает ошибку недостающей переменной `sig`

#### Scenario: Удаление переменной запроса

- **WHEN** скрипт вызывает `request.variables.set("a", "1")`, затем `request.variables.clear("a")`
- **THEN** `request.variables.get("a")` возвращает `null`, а `request.variables.isEmpty()` — `true`

### Requirement: Значения переменных запроса

`request.variables.set` SHALL приводить значение к строке так же, как `client.global.set`: строка остаётся как есть, число и логическое значение пишутся как в JavaScript, `null` и `undefined` дают пустую строку, объект — JSON. Массив SHALL завершать скрипт ошибкой со словами «collections are not supported», и запрос не отправляется.

#### Scenario: Число в переменной

- **WHEN** скрипт вызывает `request.variables.set("n", 5)`, а строка запроса `GET {{host}}/a?n={{n}}`
- **THEN** запрос уходит на `/a?n=5`

#### Scenario: Массив в переменной

- **WHEN** скрипт вызывает `request.variables.set("id", [1, 2, 3])`
- **THEN** запрос не отправляется, ошибка `pre-request script: …` содержит «collections are not supported»

### Requirement: Порядок переменных

Значение `{{name}}` SHALL браться из первого источника, где оно есть: выбранное окружение, `client.global`, `@`-переменные файла, `request.variables`, динамические переменные (`$uuid`, `$timestamp` и другие). Без выбранного окружения порядок: `client.global`, `@`-переменные файла, `request.variables`, общие переменные окружений, динамические.

#### Scenario: Переменная есть в окружении и в скрипте

- **WHEN** окружение задаёт `ts=1`, а скрипт вызывает `request.variables.set("ts", "2")`
- **THEN** в запрос подставляется `1`

### Requirement: Чтение запроса из скрипта

Скрипт SHALL читать запрос через `request.method`, `request.url.getRaw()`, `request.url.tryGetSubstituted()`, `request.body.getRaw()`, `request.body.tryGetSubstituted()` и `request.environment.get(name)`; последний возвращает `null`, если переменной нет. `getRaw()` возвращает текст как в файле, `tryGetSubstituted()` — с подставленными переменными, включая заданные скриптом выше, а неизвестные `{{…}}` оставляет как есть.

#### Scenario: Подпись тела

- **WHEN** тело запроса `{"ts": "{{ts}}"}`, скрипт сначала задаёт `ts=5`, затем читает `request.body.tryGetSubstituted()`
- **THEN** скрипт получает `{"ts": "5"}`

#### Scenario: Секрет из окружения

- **WHEN** приватное окружение задаёт `api_secret`, а скрипт вызывает `request.environment.get("api_secret")`
- **THEN** скрипт получает значение секрета

#### Scenario: Нет такой переменной окружения

- **WHEN** скрипт вызывает `request.environment.get("missing")`, а окружение её не задаёт
- **THEN** скрипт получает `null`

### Requirement: Заголовки запроса в скрипте

`request.headers.all()` SHALL возвращать массив заголовков запроса в порядке файла. `request.headers.findByName(name)` возвращает первый заголовок с этим именем без учёта регистра или `null`, если такого нет. У заголовка есть `name`, `getRawValue()` с текстом как в файле и `tryGetSubstitutedValue()` с подставленными переменными, включая заданные скриптом выше; неизвестные `{{…}}` остаются как есть.

#### Scenario: Подпись заголовка

- **WHEN** у запроса заголовок `X-Ts: {{ts}}`, скрипт задаёт `ts=5`, затем читает `request.headers.all()[0].tryGetSubstitutedValue()`
- **THEN** скрипт получает `5`, а `getRawValue()` того же заголовка возвращает `{{ts}}`

#### Scenario: Поиск заголовка без учёта регистра

- **WHEN** у запроса заголовок `Content-Type: application/json`, скрипт вызывает `request.headers.findByName("content-type")`
- **THEN** скрипт получает заголовок с `name` `Content-Type` и `getRawValue()` `application/json`

#### Scenario: Нет такого заголовка

- **WHEN** скрипт вызывает `request.headers.findByName("X-Missing")`
- **THEN** скрипт получает `null`

### Requirement: client.global и логи в скрипте перед запросом

В скрипте перед запросом SHALL работать `client.global.set/get/clear/clearAll/isEmpty`, `client.log` и `console.log`. Изменения `client.global` видны обработчикам ответа этого запроса и следующим запросам. Если запрос не отправлен, изменения не применяются.

#### Scenario: Глобальная переменная из скрипта

- **WHEN** скрипт вызывает `client.global.set("nonce", "n1")`, и запрос отправлен
- **THEN** следующий запрос подставляет `n1` в `{{nonce}}`

#### Scenario: Отклонённый запрос

- **WHEN** скрипт вызывает `client.global.set("nonce", "n1")`, а пользователь отклоняет запрос в подтверждении MCP
- **THEN** `client.global` не содержит `nonce`

### Requirement: Алгоритмы хешей и HMAC

Объект `crypto` SHALL давать хеши `crypto.sha1()`, `crypto.sha256()`, `crypto.sha384()`, `crypto.sha512()`, `crypto.md5()` и HMAC с теми же алгоритмами: `crypto.hmac.sha1()`, `crypto.hmac.sha256()`, `crypto.hmac.sha384()`, `crypto.hmac.sha512()`, `crypto.hmac.md5()`.

#### Scenario: Вектор RFC 4231

- **WHEN** скрипт считает `crypto.hmac.sha256().withTextSecret("Jefe").updateWithText("what do ya want for nothing?").digest().toHex()`
- **THEN** результат `5bdcc146bf60754e6a042426089575c75a003f089d2739839dec58b964ec3843`

#### Scenario: HMAC-SHA512, вектор RFC 4231

- **WHEN** скрипт считает `crypto.hmac.sha512().withTextSecret("Jefe").updateWithText("what do ya want for nothing?").digest().toHex()`
- **THEN** результат `164b7a7bfcf819e2e395fbe73b56e0a387bd64222e831fd610270cd7ea2505549758bf75c05a994a6d034f65f8f0e6fdcaeab1a34d4a6b4b636e070a38bce737`

#### Scenario: HMAC-SHA384, HMAC-SHA1 и HMAC-MD5

- **WHEN** скрипт считает тот же HMAC с ключом `Jefe` и данными `what do ya want for nothing?` через `crypto.hmac.sha384()`, `crypto.hmac.sha1()` и `crypto.hmac.md5()`
- **THEN** результаты в hex: `af45d2e376484031617f78d2b58a6b1b9c7ef464f5a01b47e42ec3736322445e8e2240ca5e69e2c78b3239ecfab21649`, `effcdf6ae5eb2fa2d27416d5f184df9c259a7c79` и `750c783e6ab0b503eaa86e310a5db738`

#### Scenario: Хеши строки abc

- **WHEN** скрипт считает `crypto.<алгоритм>().updateWithText("abc").digest().toHex()` для `sha1`, `sha256`, `sha384`, `sha512` и `md5`
- **THEN** результаты: `a9993e364706816aba3e25717850c26c9cd0d89d`, `ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad`, `cb00753f45a35e8bb5a03d699ac65007272c32ab0eded1631a8b605a43ff5bed8086072ba1e7cc2358baeca134c825a7`, `ddaf35a193617abacc417349ae20413112e6fa4e89a97ea20a9eeee64b55d39a2192992a274fc1a836ba3c23a3feebbd454d4423643ce80e2a9ac94fa54ca49f` и `900150983cd24fb0d6963f7d28e17f72`

### Requirement: Ввод и вывод crypto

Ключ HMAC SHALL задаваться `withTextSecret(secret, encoding)`, `withHexSecret(hex)` или `withBase64Secret(base64, urlSafe)`. Данные добавляются `updateWithText(text, encoding)`, `updateWithHex(hex)` или `updateWithBase64(base64, urlSafe)`; несколько вызовов дописывают данные подряд. `urlSafe` по умолчанию `false`. `encoding` по умолчанию UTF-8 и принимает только `UTF-8` или `UTF8` без учёта регистра; другое значение завершает скрипт ошибкой, которая называет эту кодировку. `digest()` возвращает результат с методами `toHex()` и `toBase64(urlSafe)`.

#### Scenario: Ключ в hex и вывод в base64

- **WHEN** скрипт считает `crypto.hmac.sha256().withHexSecret("4a656665").updateWithText("what do ya want ").updateWithText("for nothing?").digest().toBase64()`
- **THEN** результат `W9zBRr9gdU5qBCQmCJV1x1oAPwidJzmDnexYuWTsOEM=`

#### Scenario: Кодировка не UTF-8

- **WHEN** скрипт вызывает `crypto.sha256().updateWithText("abc", "windows-1251")`
- **THEN** запрос не отправляется, ошибка `pre-request script: …` называет `windows-1251`

#### Scenario: Кодировка UTF8

- **WHEN** скрипт вызывает `crypto.sha256().updateWithText("abc", "UTF8").digest().toHex()`
- **THEN** результат такой же, как без `encoding`

### Requirement: Неподдерживаемые API

Вызов `client.test`, `client.assert`, `crypto.subtle`, `crypto.hmac.sha3`, `jwt`, `client.global.headers`, `client.variables`, `sleep`, `setTimeout`, `clearTimeout`, `request.iteration`, `request.templateValue` в скрипте перед запросом SHALL завершать скрипт ошибкой, в тексте которой есть имя API и слова «is not supported in pre-request scripts». Запрос не отправляется.

#### Scenario: client.test перед запросом

- **WHEN** скрипт перед запросом вызывает `client.test("ok", () => {})`
- **THEN** запрос не отправляется, ошибка называет `client.test` и содержит «is not supported in pre-request scripts»

#### Scenario: client.assert перед запросом

- **WHEN** скрипт перед запросом вызывает `client.assert(true)`
- **THEN** запрос не отправляется, ошибка называет `client.assert` и содержит «is not supported in pre-request scripts»

#### Scenario: crypto.subtle перед запросом

- **WHEN** скрипт перед запросом вызывает `crypto.subtle.generateKey({ name: "ECDSA", namedCurve: "P-256" }, true, ["sign"])`
- **THEN** запрос не отправляется, ошибка называет `crypto.subtle` и содержит «is not supported in pre-request scripts»

#### Scenario: crypto.hmac.sha3 перед запросом

- **WHEN** скрипт перед запросом вызывает `crypto.hmac.sha3('512')`
- **THEN** запрос не отправляется, ошибка называет `crypto.hmac.sha3` и содержит «is not supported in pre-request scripts»

#### Scenario: jwt перед запросом

- **WHEN** скрипт перед запросом вызывает `jwt.decode("a.b.c")`
- **THEN** запрос не отправляется, ошибка называет `jwt` и содержит «is not supported in pre-request scripts»

#### Scenario: client.global.headers перед запросом

- **WHEN** скрипт перед запросом вызывает `client.global.headers.set("X-Trace", "1")`
- **THEN** запрос не отправляется, ошибка называет `client.global.headers` и содержит «is not supported in pre-request scripts»

#### Scenario: client.variables перед запросом

- **WHEN** скрипт перед запросом вызывает `client.variables.global.get("token")`
- **THEN** запрос не отправляется, ошибка называет `client.variables` и содержит «is not supported in pre-request scripts»

#### Scenario: sleep перед запросом

- **WHEN** скрипт перед запросом вызывает `sleep(100)`
- **THEN** запрос не отправляется, ошибка называет `sleep` и содержит «is not supported in pre-request scripts»

#### Scenario: setTimeout перед запросом

- **WHEN** скрипт перед запросом вызывает `setTimeout(() => {}, 100)`
- **THEN** запрос не отправляется, ошибка называет `setTimeout` и содержит «is not supported in pre-request scripts»

#### Scenario: clearTimeout перед запросом

- **WHEN** скрипт перед запросом вызывает `clearTimeout(1)`
- **THEN** запрос не отправляется, ошибка называет `clearTimeout` и содержит «is not supported in pre-request scripts»

#### Scenario: request.iteration перед запросом

- **WHEN** скрипт перед запросом вызывает `request.iteration()`
- **THEN** запрос не отправляется, ошибка называет `request.iteration` и содержит «is not supported in pre-request scripts»

#### Scenario: request.templateValue перед запросом

- **WHEN** скрипт перед запросом вызывает `request.templateValue(0)`
- **THEN** запрос не отправляется, ошибка называет `request.templateValue` и содержит «is not supported in pre-request scripts»

### Requirement: Динамические переменные в коде скрипта

Обращение к `$uuid`, `$env` или `$random` (включая любое `$random.*`) как к переменной JavaScript в скрипте перед запросом SHALL завершать скрипт ошибкой, в тексте которой есть имя переменной и слова «is not supported in pre-request scripts». Ошибка для `$uuid` подсказывает `{{$uuid}}` в запросе. Запрос не отправляется.

#### Scenario: $uuid в коде скрипта

- **WHEN** скрипт перед запросом выполняет `request.variables.set("id", $uuid)`
- **THEN** запрос не отправляется, ошибка называет `$uuid`, содержит «is not supported in pre-request scripts» и `{{$uuid}}`

#### Scenario: $env в коде скрипта

- **WHEN** скрипт перед запросом выполняет `request.variables.set("user", $env.USER)`
- **THEN** запрос не отправляется, ошибка называет `$env` и содержит «is not supported in pre-request scripts»

#### Scenario: $random в коде скрипта

- **WHEN** скрипт перед запросом выполняет `request.variables.set("q", $random.uuid)`
- **THEN** запрос не отправляется, ошибка называет `$random` и содержит «is not supported in pre-request scripts»

### Requirement: Ошибка скрипта останавливает запрос

Если скрипт перед запросом бросил исключение, превысил 500 мс или лимит памяти, запрос SHALL не отправляться. Пользователь видит ошибку с префиксом `pre-request script:` там же, где ошибку недостающей переменной.

#### Scenario: Бесконечный цикл

- **WHEN** скрипт перед запросом выполняет `while (true) {}`
- **THEN** через 500 мс запуск завершается ошибкой `pre-request script: …`, и сервер не получает запрос

### Requirement: client.exit в скрипте перед запросом

`client.exit()` в скрипте перед запросом SHALL останавливать этот скрипт. Запрос отправляется с переменными, заданными до вызова, следующие скрипты этого запроса не выполняются.

#### Scenario: Выход до подписи

- **WHEN** скрипт задаёт `ts`, вызывает `client.exit()`, а ниже задаёт `sig`
- **THEN** запрос отправляется с `ts`, а для `{{sig}}` действует обычный порядок переменных

### Requirement: Файл скрипта вне проекта

Скрипт `< путь`, который вне проекта (с учётом символьных ссылок) или содержит `{{…}}` в пути, SHALL не выполняться. Запрос не отправляется, ошибка называет путь.

#### Scenario: Скрипт из домашней папки

- **WHEN** над запросом стоит `< ../../sign.js`, и файл вне проекта
- **THEN** запрос не отправляется, ошибка называет `../../sign.js`

### Requirement: Результат скрипта во вкладке Tests

Если у запроса есть скрипт перед запросом, ответ SHALL показывать вкладку **Tests**. В ней секция «Pre-request handler» с логами и ошибкой скрипта стоит над результатами обработчиков ответа. Ответ MCP-инструмента HTTP-клиента содержит те же логи и ошибку отдельно от результатов обработчиков ответа.

#### Scenario: Логи скрипта

- **WHEN** скрипт перед запросом вызывает `client.log("signed")`, и запрос выполнен
- **THEN** во вкладке **Tests** в секции «Pre-request handler» есть строка `signed`

### Requirement: Convert to cURL and Copy со скриптом

«Convert to cURL and Copy» для запроса со скриптом перед запросом SHALL выполнять скрипт и подставлять заданные им переменные в команду. Изменения `client.global` из этого выполнения не применяются.

#### Scenario: Подпись в команде cURL

- **WHEN** пользователь копирует как cURL запрос со скриптом подписи
- **THEN** в скопированной команде есть посчитанная подпись, а `client.global` не изменился
