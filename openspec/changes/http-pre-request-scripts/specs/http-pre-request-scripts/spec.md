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

#### Scenario: Директивы внутри блока

- **WHEN** блок `< {% … %}` над запросом содержит строки `import ./auth.http`, `run #login` и `import { sign } from "sign"`
- **THEN** эти строки остаются текстом скрипта: ни одна не считается директивой и не запускает запросов

#### Scenario: Два скрипта

- **WHEN** над запросом стоят `< sign.js` и затем `< {% … %}`
- **THEN** сначала выполняется `sign.js`, затем блок

### Requirement: Блок скрипта после строки запроса

Тело запроса — строки после первой пустой строки, кроме обработчиков ответа и блока `< {% … %}`. Такой блок после строки запроса SHALL пропускаться целиком, до `%}`: его строки не входят в тело и не выполняются.

#### Scenario: Многострочный блок в теле

- **WHEN** после строки `POST {{host}}/items` и пустой строки стоит блок `< {%` из трёх строк
- **THEN** ни одна строка блока не отправляется в теле запроса

### Requirement: Блок скрипта сразу за заголовками

Блок `> {% … %}`, который стоит сразу за заголовками запроса без пустой строки, SHALL считаться обработчиком ответа, а блок `< {% … %}` на том же месте SHALL пропускаться целиком, как в теле: он не выполняется. Строки такого блока не становятся заголовками.

#### Scenario: Блок без пустой строки

- **WHEN** за строкой запроса идут заголовок `Accept: */*` и сразу блок `< {%` со строкой `x: 1`
- **THEN** у запроса один заголовок `Accept`, строка `x: 1` заголовком не считается, блок не выполняется

### Requirement: Ошибки разбора блока скрипта

Файл с неоднозначным блоком `< {% … %}` SHALL не разбираться целиком, и ни один его запрос не отправляется, если: блок не закрыт `%}` до следующего `###` или конца файла; после закрывающего `%}` на той же строке есть текст; у блока после строки запроса закрывающий `%}` стоит в комментарии `//` или `/* … */`; после закрытого блока в файле есть лишний `%}` не на строке комментария `#` или `//`; под скриптом в блоке нет строки запроса. Ошибка называет номер строки.

#### Scenario: Незакрытый блок

- **WHEN** блок `< {%` над запросом не закрыт до следующего `###`
- **THEN** ошибка говорит, что скрипт не закрыт `%}`, и называет строку `< {%`; ни один запрос файла не отправляется

#### Scenario: %} внутри строки JavaScript

- **WHEN** в блоке `< {%` над запросом стоит строка `const s = "100%}";`
- **THEN** ошибка говорит о тексте после `%}` и называет эту строку; ни один запрос файла не отправляется

#### Scenario: %} в комментарии блока после запроса

- **WHEN** после строки `POST {{host}}/items` и тела стоит блок `< {%`, а его строка `// marker %}` закрывает блок раньше времени
- **THEN** ошибка говорит о неожиданном `%}` и называет номер строки; ни один запрос файла не отправляется

#### Scenario: Скрипт без запроса

- **WHEN** после последнего `###` стоит блок `< {% … %}`, а строки запроса под ним нет
- **THEN** ошибка говорит, что у скрипта нет запроса, и называет строку скрипта

### Requirement: Когда выполняется скрипт

Скрипты перед запросом SHALL выполняться перед каждой отправкой запроса: по кнопке запуска, при Run All и из MCP-инструмента HTTP-клиента. В MCP скрипт выполняется до того, как пользователю показывают запрос на подтверждение.

#### Scenario: Повторный запуск

- **WHEN** пользователь дважды запускает запрос со скриптом `request.variables.set("ts", Date.now().toString())`
- **THEN** каждый запрос уходит со своим значением `ts`

#### Scenario: Подтверждение в MCP

- **WHEN** агент запускает запрос со скриптом подписи через MCP
- **THEN** на подтверждение показывается запрос с уже подставленной подписью

### Requirement: Переменные запроса

`request.variables.set(name, value)` SHALL задавать переменную, которая подставляется в `{{name}}` этого запроса. `request.variables.get(name)` возвращает её или `null`, если её нет. `isEmpty()`, `clear(name)` и `clearAll()` проверяют, удаляют одну и удаляют все переменные запроса. Переменная живёт до конца отправки этого запроса и не видна другим запросам. Отдельно в истории она не хранится: её значение попадает туда только там, где подставлено в отправленный запрос.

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

### Requirement: Порядок переменных с выбранным окружением

При выбранном окружении значение `{{name}}` SHALL браться из первого источника, где оно есть: выбранное окружение приватного файла окружений, выбранное окружение публичного файла, `$shared` приватного файла, `$shared` публичного файла, `client.global`, `@`-переменные файла, `request.variables`, динамические переменные (`$uuid`, `$timestamp` и другие).

#### Scenario: Переменная есть в окружении и в скрипте

- **WHEN** выбранное окружение задаёт `ts=1`, а скрипт вызывает `request.variables.set("ts", "2")`
- **THEN** в запрос подставляется `1`

#### Scenario: Переменная есть в файле и в скрипте

- **WHEN** файл задаёт `@ts = 1`, окружение и `client.global` не задают `ts`, а скрипт вызывает `request.variables.set("ts", "2")`
- **THEN** в запрос подставляется `1`

#### Scenario: Переменная есть только в скрипте

- **WHEN** окружение, `$shared`, `client.global` и файл не задают `sig`, а скрипт вызывает `request.variables.set("sig", "abc")`
- **THEN** в запрос подставляется `abc`

### Requirement: Порядок переменных без окружения

Без выбранного окружения значение `{{name}}` SHALL браться из первого источника, где оно есть: `client.global`, `@`-переменные файла, `$shared` приватного файла окружений, `$shared` публичного файла, `request.variables`, динамические переменные.

#### Scenario: Общие переменные выше переменных скрипта

- **WHEN** окружение не выбрано, `$shared` задаёт `ts=1`, а скрипт вызывает `request.variables.set("ts", "2")`
- **THEN** в запрос подставляется `1`

#### Scenario: Переменная файла выше общих

- **WHEN** окружение не выбрано, файл задаёт `@host = a.test`, а `$shared` задаёт `host=b.test`
- **THEN** в запрос подставляется `a.test`

### Requirement: Динамические переменные в одном запуске

Каждая динамическая переменная (`{{$uuid}}`, `{{$random.uuid}}`, `{{$timestamp}}`, `{{$isoTimestamp}}`, `{{$randomInt}}`, `{{$random.integer}}`) SHALL получать одно значение на запуск запроса: все её вхождения в запросе и в результатах `tryGetSubstituted()` скрипта совпадают. Следующий запуск получает новое значение.

#### Scenario: Подписанное тело с $uuid

- **WHEN** тело запроса `{"id": "{{$uuid}}"}`, а скрипт считает HMAC от `request.body.tryGetSubstituted()`
- **THEN** сервер получает тело с тем же `id`, от которого посчитана подпись

#### Scenario: Два вхождения в одном запросе

- **WHEN** URL содержит `?a={{$uuid}}&b={{$uuid}}`
- **THEN** `a` и `b` в отправленном запросе равны

### Requirement: Чтение запроса из скрипта

Скрипт SHALL читать запрос через `request.method`, `request.url.getRaw()`, `request.url.tryGetSubstituted()`, `request.body.getRaw()`, `request.body.tryGetSubstituted()` и `request.environment.get(name)`. `environment.get` читает только выбранное окружение и `$shared` и возвращает `null`, если там переменной нет. `getRaw()` возвращает текст как в файле, `tryGetSubstituted()` — в том виде, как он уйдёт на сервер, с переменными, заданными и скриптом выше; неизвестные `{{…}}` остаются как есть.

#### Scenario: Подпись тела

- **WHEN** тело запроса `{"ts": "{{ts}}"}`, скрипт сначала задаёт `ts=5`, затем читает `request.body.tryGetSubstituted()`
- **THEN** скрипт получает `{"ts": "5"}`

#### Scenario: Секрет из окружения

- **WHEN** приватное окружение задаёт `api_secret`, а скрипт вызывает `request.environment.get("api_secret")`
- **THEN** скрипт получает значение секрета

#### Scenario: Тело формы

- **WHEN** у запроса `Content-Type: application/x-www-form-urlencoded`, тело из строк `a = 1` и `b = x y`, и скрипт читает `request.body.tryGetSubstituted()`
- **THEN** скрипт получает тело в том виде, в каком оно уйдёт на сервер

#### Scenario: Переменная файла не видна через environment.get

- **WHEN** файл задаёт `@token = t1`, окружение и `$shared` не задают `token`, а скрипт вызывает `request.environment.get("token")`
- **THEN** скрипт получает `null`, а `{{token}}` в запросе подставляется `t1`

#### Scenario: Нет такой переменной окружения

- **WHEN** скрипт вызывает `request.environment.get("missing")`, а окружение её не задаёт
- **THEN** скрипт получает `null`

### Requirement: Заголовки запроса в скрипте

`request.headers.all()` SHALL возвращать массив заголовков запроса в порядке файла. `request.headers.findByName(name)` возвращает первый заголовок с этим именем без учёта регистра, тем же объектом, что и элемент `all()`, или `null`, если такого нет.

#### Scenario: Поиск заголовка без учёта регистра

- **WHEN** у запроса заголовок `Content-Type: application/json`, скрипт вызывает `request.headers.findByName("content-type")`
- **THEN** скрипт получает заголовок с `name` `Content-Type` и `getRawValue()` `application/json`

#### Scenario: Нет такого заголовка

- **WHEN** скрипт вызывает `request.headers.findByName("X-Missing")`
- **THEN** скрипт получает `null`

### Requirement: Значение заголовка в скрипте

У заголовка из `request.headers` SHALL быть `name`, `getRawValue()` с текстом значения как в файле и `tryGetSubstitutedValue()` со значением, как оно уйдёт на сервер, с переменными, заданными и скриптом выше. Неизвестные `{{…}}` остаются как есть.

#### Scenario: Подпись заголовка

- **WHEN** у запроса заголовок `X-Ts: {{ts}}`, скрипт задаёт `ts=5`, затем читает `request.headers.all()[0].tryGetSubstitutedValue()`
- **THEN** скрипт получает `5`, а `getRawValue()` того же заголовка возвращает `{{ts}}`

#### Scenario: Basic-авторизация

- **WHEN** у запроса заголовок `Authorization: Basic user pass`, скрипт читает `request.headers.findByName("Authorization").tryGetSubstitutedValue()`
- **THEN** скрипт получает `Basic dXNlcjpwYXNz`, как уйдёт на сервер

### Requirement: client.global и логи в скрипте перед запросом

В скрипте перед запросом SHALL работать `client.global.set/get/clear/clearAll/isEmpty`, `client.log` и `console.log`. Изменения `client.global` видны обработчикам ответа этого запроса и следующим запросам. Если запрос не отправлен, изменения не применяются.

#### Scenario: Глобальная переменная из скрипта

- **WHEN** скрипт вызывает `client.global.set("nonce", "n1")`, и запрос отправлен
- **THEN** следующий запрос подставляет `n1` в `{{nonce}}`

#### Scenario: Отклонённый запрос

- **WHEN** скрипт вызывает `client.global.set("nonce", "n1")`, а пользователь отклоняет запрос в подтверждении MCP
- **THEN** `client.global` не содержит `nonce`

### Requirement: Алгоритмы хешей и HMAC

В скрипте перед запросом объект `crypto` SHALL давать хеши `crypto.sha1()`, `crypto.sha256()`, `crypto.sha384()`, `crypto.sha512()`, `crypto.md5()` и HMAC с теми же алгоритмами: `crypto.hmac.sha1()`, `crypto.hmac.sha256()`, `crypto.hmac.sha384()`, `crypto.hmac.sha512()`, `crypto.hmac.md5()`. В обработчиках ответа `> {% … %}` объекта `crypto` нет.

#### Scenario: Вектор RFC 4231

- **WHEN** скрипт считает `crypto.hmac.sha256().withTextSecret("Jefe").updateWithText("what do ya want for nothing?").digest().toHex()`
- **THEN** результат `5bdcc146bf60754e6a042426089575c75a003f089d2739839dec58b964ec3843`

#### Scenario: HMAC-SHA512, вектор RFC 4231

- **WHEN** скрипт считает `crypto.hmac.sha512().withTextSecret("Jefe").updateWithText("what do ya want for nothing?").digest().toHex()`
- **THEN** результат `164b7a7bfcf819e2e395fbe73b56e0a387bd64222e831fd610270cd7ea2505549758bf75c05a994a6d034f65f8f0e6fdcaeab1a34d4a6b4b636e070a38bce737`

#### Scenario: HMAC-SHA384, HMAC-SHA1 и HMAC-MD5

- **WHEN** скрипт считает тот же HMAC с ключом `Jefe` и данными `what do ya want for nothing?` через `crypto.hmac.sha384()`, `crypto.hmac.sha1()` и `crypto.hmac.md5()`
- **THEN** результаты в hex: `af45d2e376484031617f78d2b58a6b1b9c7ef464f5a01b47e42ec3736322445e8e2240ca5e69e2c78b3239ecfab21649`, `effcdf6ae5eb2fa2d27416d5f184df9c259a7c79` и `750c783e6ab0b503eaa86e310a5db738`

#### Scenario: crypto в обработчике ответа

- **WHEN** обработчик ответа `> {% … %}` вызывает `crypto.sha256()`
- **THEN** обработчик завершается ошибкой, что `crypto` не определён

#### Scenario: Хеши строки abc

- **WHEN** скрипт считает `crypto.<алгоритм>().updateWithText("abc").digest().toHex()` для `sha1`, `sha256`, `sha384`, `sha512` и `md5`
- **THEN** результаты: `a9993e364706816aba3e25717850c26c9cd0d89d`, `ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad`, `cb00753f45a35e8bb5a03d699ac65007272c32ab0eded1631a8b605a43ff5bed8086072ba1e7cc2358baeca134c825a7`, `ddaf35a193617abacc417349ae20413112e6fa4e89a97ea20a9eeee64b55d39a2192992a274fc1a836ba3c23a3feebbd454d4423643ce80e2a9ac94fa54ca49f` и `900150983cd24fb0d6963f7d28e17f72`

### Requirement: Ключ, данные и результат crypto

Ключ HMAC SHALL задаваться `withTextSecret(secret, encoding)`, `withHexSecret(hex)` или `withBase64Secret(base64, urlSafe)`. Данные добавляются `updateWithText(text, encoding)`, `updateWithHex(hex)` или `updateWithBase64(base64, urlSafe)`; несколько вызовов дописывают данные подряд. `urlSafe` по умолчанию `false`. `digest()` возвращает результат с методами `toHex()` и `toBase64(urlSafe)`.

#### Scenario: Ключ в hex и вывод в base64

- **WHEN** скрипт считает `crypto.hmac.sha256().withHexSecret("4a656665").updateWithText("what do ya want ").updateWithText("for nothing?").digest().toBase64()`
- **THEN** результат `W9zBRr9gdU5qBCQmCJV1x1oAPwidJzmDnexYuWTsOEM=`

### Requirement: Кодировка текста в crypto

`encoding` в `withTextSecret` и `updateWithText` SHALL по умолчанию быть UTF-8 и принимать только `UTF-8` или `UTF8` без учёта регистра. Другое значение завершает скрипт ошибкой, которая называет эту кодировку, и запрос не отправляется.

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

### Requirement: Прочие динамические переменные в коде скрипта

Динамические переменные, кроме `$uuid`, `$env` и `$random`, как переменные JavaScript в скрипте перед запросом SHALL быть не объявлены: обращение к `$isoTimestamp`, `$timestamp` или `$randomInt` завершает скрипт ошибкой ReferenceError движка, и запрос не отправляется.

#### Scenario: $isoTimestamp в коде скрипта

- **WHEN** скрипт перед запросом выполняет `request.variables.set("t", $isoTimestamp)`
- **THEN** запрос не отправляется, ошибка `pre-request script: …` называет `$isoTimestamp`

### Requirement: Promise в скрипте перед запросом

После выполнения кода скрипта перед запросом SHALL выполняться все его отложенные задачи promise (`.then`, `.catch`, продолжения async-функций), в тех же лимитах и с той же отменой. Изменения `client.global` и `request.variables` из этих задач действуют. Необработанный отказ promise, в том числе исключение async-функции после `await`, останавливает запрос, как исключение в коде скрипта; отказ, который обработан `catch`, хотя бы и позже, ошибкой не считается. `client.exit()` из задачи завершает скрипт успешно, оставшиеся задачи не выполняются. Если последнее выражение скрипта — promise, который после всех задач не завершился, запрос не отправляется, ошибка содержит «promise is still pending».

#### Scenario: Переменная из then

- **WHEN** скрипт выполняет `Promise.resolve().then(() => client.global.set("nonce", "n1"))`, и запрос отправлен
- **THEN** следующий запрос подставляет `n1` в `{{nonce}}`

#### Scenario: Исключение после await в async-функции

- **WHEN** скрипт объявляет `async function f() { await null; throw new Error("late"); }` и вызывает `f()`
- **THEN** запрос не отправляется, ошибка `pre-request script: …` содержит `late`

#### Scenario: Отказ, обработанный позже

- **WHEN** скрипт выполняет `const p = Promise.reject(new Error("x")); Promise.resolve().then(() => p.catch(() => {}));`
- **THEN** ошибки нет, запрос отправляется

#### Scenario: client.exit в then

- **WHEN** скрипт выполняет `Promise.resolve().then(() => client.exit()).then(() => request.variables.set("a", "1"))`
- **THEN** запрос отправляется, переменная `a` не задана

#### Scenario: Незавершённый promise последним выражением

- **WHEN** последнее выражение скрипта — `new Promise(() => {})`
- **THEN** запрос не отправляется, ошибка `pre-request script: …` содержит «promise is still pending»

### Requirement: await в скрипте перед запросом

`await` на верхнем уровне скрипта перед запросом SHALL завершать скрипт до выполнения ошибкой «await is not supported in pre-request scripts». Запрос не отправляется.

#### Scenario: await sleep из примера JetBrains

- **WHEN** скрипт перед запросом содержит `await sleep(100)` на верхнем уровне
- **THEN** запрос не отправляется, ошибка `pre-request script: …` содержит «await is not supported in pre-request scripts», и строки скрипта до `await` не выполняются

### Requirement: Ошибка скрипта останавливает запрос

Если скрипт перед запросом бросил исключение или превысил лимит времени или памяти, запрос SHALL не отправляться и в историю не попадать. Пользователь видит ошибку с префиксом `pre-request script:` там же, где ошибку недостающей переменной; в тексте ошибки есть строки `client.log`, записанные до неё.

#### Scenario: Бесконечный цикл

- **WHEN** скрипт перед запросом выполняет `while (true) {}`
- **THEN** через 500 мс запуск завершается ошибкой `pre-request script: …`, и сервер не получает запрос

#### Scenario: Логи до таймаута

- **WHEN** скрипт выполняет `client.log("a"); while (true) {}`
- **THEN** запуск завершается ошибкой таймаута, текст которой содержит `a`, запрос не отправляется

#### Scenario: Stop во время скрипта

- **WHEN** скрипт выполняет `while (true) {}`, и пользователь нажимает Stop
- **THEN** скрипт прерывается раньше 500 мс, запрос не отправляется

#### Scenario: Логи до исключения

- **WHEN** скрипт вызывает `client.log("step 1")`, затем `throw new Error("no key")`
- **THEN** запрос не отправляется, ошибка содержит `pre-request script:`, `no key` и `step 1`, в истории записи нет

### Requirement: Лимиты скрипта перед запросом

Каждый скрипт перед запросом SHALL укладываться в 500 мс, считая чтение его файла `< путь` и выполнение задач его promise, и в 64 МБ памяти JavaScript. Все скрипты одного запроса вместе SHALL укладываться в 64 МБ на исходники скриптов, данные запроса, заданные переменные и работу `crypto` и `tryGetSubstituted()`. Превышение даёт ошибку `pre-request script: timed out after 500 ms` или `pre-request script: out of memory …`.

#### Scenario: Два скрипта по 300 мс

- **WHEN** над запросом стоят два скрипта, каждый работает около 300 мс
- **THEN** оба выполняются, запрос отправляется

#### Scenario: Строка больше лимита памяти

- **WHEN** скрипт выполняет `"x".repeat(100 * 1024 * 1024)`
- **THEN** запрос не отправляется, ошибка `pre-request script: …` содержит `out of memory`

#### Scenario: Файл скрипта больше 64 МБ

- **WHEN** над запросом стоит `< big.js`, а файл `big.js` в проекте больше 64 МБ
- **THEN** скрипт не выполняется, запрос не отправляется, ошибка `pre-request script: …` содержит `out of memory`

### Requirement: client.exit в скрипте перед запросом

`client.exit()` в скрипте перед запросом SHALL останавливать только этот скрипт. Следующие скрипты того же запроса выполняются, запрос отправляется с переменными, заданными до вызова и в следующих скриптах.

#### Scenario: Выход до подписи

- **WHEN** скрипт задаёт `ts`, вызывает `client.exit()`, а ниже задаёт `sig`
- **THEN** запрос отправляется с `ts`, а для `{{sig}}` действует обычный порядок переменных

#### Scenario: Выход в первом из двух скриптов

- **WHEN** над запросом стоят `< {% request.variables.set("a", "1"); client.exit(); %}` и затем `< {% request.variables.set("b", "2"); %}`
- **THEN** второй скрипт выполняется, запрос отправляется с `a=1` и `b=2`

### Requirement: Файл скрипта вне проекта

Скрипт `< путь`, который вне проекта (с учётом символьных ссылок) или содержит `{{…}}` в пути, SHALL не выполняться. Запрос не отправляется, ошибка называет путь.

#### Scenario: Скрипт из домашней папки

- **WHEN** над запросом стоит `< ../../sign.js`, и файл вне проекта
- **THEN** запрос не отправляется, ошибка называет `../../sign.js`

#### Scenario: Переменная в пути скрипта

- **WHEN** над запросом стоит `< {{dir}}/sign.js`
- **THEN** скрипт не выполняется, запрос не отправляется, ошибка называет `{{dir}}/sign.js`

### Requirement: Пути в несохранённом файле

В `.http`-файле, который ещё не сохранён на диск, относительные пути `< ./файл` в теле и `< путь` скрипта перед запросом SHALL отсчитываться от корня проекта, одинаково в `request.body.tryGetSubstituted()` и в отправленном запросе.

#### Scenario: Тело из файла в несохранённом файле

- **WHEN** в несохранённом файле тело запроса `< ./payload.txt`, в корне проекта лежит `payload.txt` с текстом `project`, а скрипт над запросом читает `request.body.tryGetSubstituted()`
- **THEN** скрипт получает `project`, и сервер получает тело `project`

### Requirement: Результат скрипта во вкладке Tests

Если у отправленного запроса есть хотя бы один скрипт перед запросом, даже пустой, ответ SHALL показывать вкладку **Tests**. Если скрипты что-то вывели, в ней над результатами обработчиков ответа стоит секция «Pre-request script» с этими логами. Ответ MCP-инструмента HTTP-клиента на подтверждённый запрос содержит те же логи.

#### Scenario: Логи скрипта

- **WHEN** скрипт перед запросом вызывает `client.log("signed")`, и запрос выполнен
- **THEN** во вкладке **Tests** в секции «Pre-request script» есть строка `signed`

#### Scenario: Пустой блок

- **WHEN** над запросом стоит пустой `< {% %}`, и запрос выполнен
- **THEN** у ответа есть вкладка **Tests** с пустым состоянием «No tests», секции «Pre-request script» нет

#### Scenario: Логи скрипта в MCP

- **WHEN** агент запускает через MCP запрос, скрипт которого вызывает `client.log("signed")`, и пользователь подтверждает запрос
- **THEN** ответ инструмента содержит строку `signed`

### Requirement: Ошибка подготовки запроса со скриптом в MCP

Если у запроса, который агент запускает через MCP-инструмент HTTP-клиента, есть скрипт перед запросом, и подготовка запроса до подтверждения завершилась любой ошибкой (ошибка или лимит скрипта, файл скрипта вне проекта, недостающая переменная и другие), агент SHALL получать только сообщение «Could not prepare the request with a pre-request script; run it in the IDE to see why»: ни текста ошибки, ни логов скрипта. Подтверждение не показывается, запрос не отправляется. Полную ошибку пользователь видит, запустив запрос в IDE.

#### Scenario: Ошибка скрипта в MCP

- **WHEN** агент запускает через MCP запрос, скрипт которого вызывает `client.log("secret")`, затем `throw new Error("no key")`
- **THEN** агент получает «Could not prepare the request with a pre-request script; run it in the IDE to see why», в ответе нет ни `no key`, ни `secret`, подтверждение не показывается, запрос не отправляется

#### Scenario: Значение окружения в исключении

- **WHEN** приватное окружение задаёт `token`, а скрипт запроса, который агент запускает через MCP, выполняет `throw new Error(request.environment.get("token"))`
- **THEN** агент получает то же фиксированное сообщение, значения `token` в ответе нет

#### Scenario: Ошибка подготовки после скрипта

- **WHEN** скрипт вызывает `request.variables.set("path", "/secret")`, строка запроса `GET {{path}}`, и подготовка запроса через MCP завершается ошибкой
- **THEN** агент получает то же фиксированное сообщение, `/secret` в ответе нет

### Requirement: Логи скрипта в истории

Логи скрипта перед запросом SHALL сохраняться в истории запросов вместе с ответом, так же как логи обработчиков ответа: туда попадает всё, что скрипт вывел через `client.log` и `console.log`. Записи истории без логов скрипта перед запросом открываются, секции «Pre-request script» у них нет.

#### Scenario: Логи в истории

- **WHEN** скрипт вызвал `client.log("signed")`, запрос выполнен, и пользователь открывает его из истории
- **THEN** во вкладке **Tests** в секции «Pre-request script» есть строка `signed`

#### Scenario: Старая запись истории

- **WHEN** пользователь открывает запись истории, сохранённую без логов скрипта перед запросом
- **THEN** запись открывается с ответом и выводом обработчиков, секции «Pre-request script» нет

### Requirement: Convert to cURL and Copy со скриптом

«Convert to cURL and Copy» для запроса со скриптом перед запросом SHALL выполнять скрипт и подставлять заданные им переменные в команду. Изменения `client.global` из этого выполнения не применяются.

#### Scenario: Подпись в команде cURL

- **WHEN** пользователь копирует как cURL запрос со скриптом подписи
- **THEN** в скопированной команде есть посчитанная подпись, а `client.global` не изменился

#### Scenario: Скрипт вне проекта при копировании

- **WHEN** пользователь копирует как cURL запрос со строкой `< ../../x.js` над ним, и файл вне проекта
- **THEN** появляется ошибка с путём `../../x.js`, скрипт не выполняется, буфер обмена не меняется

### Requirement: Запуск по текущему тексту файла

Кнопка запуска в левом поле, ⌘Enter (Ctrl+Enter) и «Convert to cURL and Copy» SHALL находить запрос только по разбору текущего текста редактора. Пока после правки файл не разобран заново, кнопки в левом поле ничего не запускают. Если файл изменился, пока ⌘Enter или «Convert to cURL and Copy» ждут разбора, действие ничего не отправляет и не копирует.

#### Scenario: Клик по кнопке после правки

- **WHEN** пользователь вставил над запросом строки `GET /new` и `###` и сразу, до обновления кнопок в левом поле, кликает по кнопке запуска
- **THEN** ничего не отправляется

#### Scenario: Правка во время разбора

- **WHEN** пользователь нажал ⌘Enter и изменил файл, пока идёт разбор
- **THEN** ничего не отправляется
