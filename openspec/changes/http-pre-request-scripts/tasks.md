Работаем в ветке от `main`, весь change — один PR. Решения, на которые ссылаются задачи, — в design.md, «Принятые решения».

## 1. Разбор (crate ide-http)

- [ ] 1.1 Переименовать `ResponseHandler` в `Script`, добавить `RawRequest.pre_scripts`, распознавать `< {% … %}` и `< path` в преамбуле. Проверка: `cargo nextest run -p ide-http -E 'test(parse)'` → новые тесты «многострочный блок над запросом», «два скрипта по порядку», «строки блока не считаются строкой запроса и `@var`», «скрипт в начале файла без `###`», «пустая строка и комментарий между скриптом и строкой запроса» проходят.
- [ ] 1.2 Пропускать многострочный `< {% … %}` после строки запроса целиком. Проверка: `cargo nextest run -p ide-http -E 'test(parse)'` → тест «блок после строки запроса не попадает в тело» проходит.

## 2. Движок и crypto (crate ide-http)

- [ ] 2.1 Добавить `run_pre_request` в `script.rs`: прелюдия запроса, `request.variables`, `client.global`, логи, лимиты обработчиков. Проверка: `cargo nextest run -p ide-http -E 'test(script)'` → тесты «переменные запроса», «`request.variables.get` и `request.environment.get` возвращают `null` для неизвестного имени», «`isEmpty/clear/clearAll`», «число приводится к строке», «массив отклоняется с collections are not supported», «исключение», «таймаут 500 мс», «client.exit: запрос уходит с заданным до вызова» проходят.
- [ ] 2.2 Сделать `tryGetSubstituted()`, `tryGetSubstitutedValue()` и `request.environment.get()` нативными функциями, добавить `request.headers.all()` и `findByName` с `name`, `getRawValue()`, `tryGetSubstitutedValue()` у заголовка. Проверка: `cargo nextest run -p ide-http -E 'test(script)'` → тесты «tryGetSubstituted видит переменную, заданную выше», «заголовок: getRawValue и tryGetSubstitutedValue», «findByName без учёта регистра» и «findByName возвращает null» проходят.
- [ ] 2.3 Добавить `crypto` и `crypto.hmac` с `sha1`, `sha256`, `sha384`, `sha512`, `md5` на `sha1`, `sha2`, `md-5`, `hmac`, `base64`; `encoding` — только `UTF-8`/`UTF8`, иначе ошибка с именем кодировки. Методы и параметры как у JetBrains: `updateWithText(text, encoding)`, `updateWithHex`, `updateWithBase64(base64, urlSafe)`, `withTextSecret(secret, encoding)`, `withHexSecret`, `withBase64Secret(base64, urlSafe)`, `digest().toHex()`, `digest().toBase64(urlSafe)`. Проверка: `cargo nextest run -p ide-http -E 'test(crypto)'` → векторы RFC 4231 для HMAC-SHA256, HMAC-SHA384 и HMAC-SHA512, векторы из spec для HMAC-SHA1, HMAC-MD5 и хешей `abc`, тесты hex/base64/url-safe ключей и данных, несколько `update*` подряд, «кодировка windows-1251 — ошибка», «UTF8 равно умолчанию» и пример HMAC из Crypto API reference JetBrains проходят.
- [ ] 2.4 Ошибки «… is not supported in pre-request scripts» для `client.test`, `client.assert`, `crypto.subtle`, `crypto.hmac.sha3`, `jwt`, `client.global.headers`, `client.variables`, `sleep`, `setTimeout`, `clearTimeout`, `request.iteration`, `request.templateValue`, а также `$uuid` (с подсказкой `{{$uuid}}`), `$env` и `$random` как переменных JavaScript. Проверка: `cargo nextest run -p ide-http -E 'test(script)'` → тест на каждый API из списка «неподдерживаемый API называет себя, запрос не отправлен», «`$uuid` в коде: ошибка с подсказкой `{{$uuid}}`» «`$env.USER` в коде: ошибка называет `$env`» и «`$random.uuid` в коде: ошибка называет `$random`» проходят.

## 3. Переменные и подготовка (crate ide-http)

- [ ] 3.1 Добавить слой `request_vars` в `Resolver`. Проверка: `cargo nextest run -p ide-http -E 'test(env)'` → тесты порядка с окружением (окружение, `client.global`, файл, `request.variables`, как у JetBrains) и без окружения проходят.
- [ ] 3.2 Выполнять скрипты в `prepare_unchecked`, проверять `< file.js` через `outside_project`, добавить `pre_globals` и `pre_result` в `PreparedRun`, объединять дельты в `execute_prepared`. Проверка: `cargo nextest run -p ide-http --test pre_request_scripts` → тесты «HMAC-подпись принята сервером», «ошибка скрипта, сервер не получил соединения», «файл вне проекта», «client.global виден обработчику ответа и следующему запросу» проходят.
- [ ] 3.3 Добавить `HttpExchange.pre_script`. Проверка: `cargo nextest run -p ide-http` → все тесты crate проходят.

## 4. Вызывающие (crate ide-host)

- [ ] 4.1 Команда отправки запроса применяет объединённую дельту. Проверка: `cargo nextest run -p ide-host -E 'test(http)'` → проходит.
- [ ] 4.2 MCP-инструмент возвращает `pre_script`, при отклонённом запросе `pre_globals` не применяется. Проверка: `cargo nextest run -p ide-host -E 'test(mcp)'` → тест «отклонённый запрос не меняет client.global» проходит.
- [ ] 4.3 «Convert to cURL and Copy» выполняет скрипт и отбрасывает изменения `client.global`. Проверка: `cargo nextest run -p ide-http --test file_body` → тест «подпись в команде cURL» проходит.
- [ ] 4.4 Прогнать линтеры. Проверка: `cargo clippy -p ide-http -p ide-host --all-targets -- -D warnings` и `cargo fmt --all --check` → без ошибок.

## 5. Интерфейс и документация (src/features/http-client, docs)

- [ ] 5.1 Пересобрать привязки. Проверка: `pnpm gen:bindings` → `git diff --stat src/bindings.ts` показывает только `preScript` и связанные типы.
- [ ] 5.2 Секция «Pre-request handler» во вкладке **Tests**, строки в `en.json` и `zh.json`. Проверка: `pnpm vitest run src/features/http-client` → тесты «вкладка Tests только со скриптом перед запросом» и «секция над результатами обработчиков» проходят.
- [ ] 5.3 Подсветка JavaScript в `< {% … %}`. Проверка: `pnpm vitest run src/features/http-client` → тест подсветки проходит.
- [ ] 5.4 Раздел «Pre-request scripts» в `docs/en/guide/http-client.mdx` и `docs/zh/guide/http-client.mdx`, убрать пункты из «Not supported», написать, что скрипт видит приватные переменные и не перекрывает переменную окружения, `client.global` и файла, и перечислить в «Not supported» API JetBrains, которых нет (список из «Вне объёма» proposal.md), включая `await` вне функции, `import` и динамические переменные в коде скрипта (`$uuid`, `$env` и `$random.*` дают ошибку «is not supported», `$isoTimestamp` и другие — ReferenceError). Проверка: `npx mint broken-links` в `docs/` → без ошибок.
- [ ] 5.5 Проверить типы и линтер фронтенда. Проверка: `pnpm typecheck` и `pnpm lint` → без ошибок.

## 6. Проверка в приложении

- [ ] 6.1 Отправить запрос из примера design.md на тестовый сервер, который проверяет подпись. Проверка: ответ 200, в истории запрос с подставленной подписью.
- [ ] 6.2 Проверить вкладку **Tests** в Islands Light и Islands Dark и на узком окне. Проверка: скриншоты трёх состояний, длинная строка лога переносится, секции различимы с клавиатуры и в скринридере.
- [ ] 6.3 Прогнать e2e HTTP-клиента. Проверка: `pnpm e2e` для HTTP-клиента → проходит.

## 7. Завершение

- [ ] 7.1 Сверить `specs/http-pre-request-scripts/spec.md` с тем, что получилось после apply: список API, порядок переменных, тексты ошибок; сверить имена методов и параметры ещё раз с Crypto API reference и HTTP request and response reference JetBrains. Проверка: `openspec validate http-pre-request-scripts --strict` → valid, расхождений со сделанным нет.
- [ ] 7.2 Убрать из deltas историю («было → стало»), имена changes и пути к файлам. Проверка: `grep -n "было\|раньше\|прежн" openspec/changes/http-pre-request-scripts/specs -r` → пусто.
- [ ] 7.3 Перед archive убедиться, что в tasks.md нет `[ ]`. Проверка: `grep -n "\[ \]" openspec/changes/http-pre-request-scripts/tasks.md` → пусто.
