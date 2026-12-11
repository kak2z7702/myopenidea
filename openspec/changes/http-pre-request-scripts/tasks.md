Задачи заводим, когда change берём в работу. Работаем в ветке от `main`: в `fork-tooling` кода обработчиков ответа нет. До решения по открытым вопросам 1–3 из design.md задачи 3.2, 5.4 и 4.3 не начинаем.

## 1. Разбор (crate ide-http)

- [ ] 1.1 Переименовать `ResponseHandler` в `Script`, добавить `RawRequest.pre_scripts`, распознавать `< {% … %}` и `< path` в преамбуле. Проверка: `cargo nextest run -p ide-http -E 'test(parse)'` → новые тесты «многострочный блок над запросом», «два скрипта по порядку», «строки блока не считаются строкой запроса и `@var`» проходят.
- [ ] 1.2 Пропускать многострочный `< {% … %}` после строки запроса целиком. Проверка: `cargo nextest run -p ide-http -E 'test(parse)'` → тест «блок после строки запроса не попадает в тело» проходит.

## 2. Движок и crypto (crate ide-http)

- [ ] 2.1 Добавить `run_pre_request` в `script.rs`: прелюдия запроса, `request.variables`, `client.global`, логи, лимиты обработчиков. Проверка: `cargo nextest run -p ide-http -E 'test(script)'` → тесты «переменные запроса», «исключение», «таймаут 500 мс», «client.exit» проходят.
- [ ] 2.2 Сделать `tryGetSubstituted()` и `request.environment.get()` нативными функциями. Проверка: `cargo nextest run -p ide-http -E 'test(script)'` → тест «tryGetSubstituted видит переменную, заданную выше» проходит.
- [ ] 2.3 Добавить `crypto.sha256/sha512` и `crypto.hmac.sha256/sha512` на `sha2`, `hmac`, `base64`. Проверка: `cargo nextest run -p ide-http -E 'test(crypto)'` → векторы RFC 4231 для HMAC-SHA256 и HMAC-SHA512 и тесты hex/base64-ключей проходят.
- [ ] 2.4 Ошибки для `client.test`, `client.assert`, `crypto.subtle`, `jwt`, `crypto.hmac.sha3`. Проверка: `cargo nextest run -p ide-http -E 'test(script)'` → тест «неподдерживаемый API называет себя» проходит.

## 3. Переменные и подготовка (crate ide-http)

- [ ] 3.1 Добавить слой `request_vars` в `Resolver`. Проверка: `cargo nextest run -p ide-http -E 'test(env)'` → тесты порядка с окружением и без проходят.
- [ ] 3.2 Выполнять скрипты в `prepare_unchecked`, проверять `< file.js` через `outside_project`, добавить `pre_globals` и `pre_result` в `PreparedRun`, объединять дельты в `execute_prepared`. Проверка: `cargo nextest run -p ide-http --test pre_request_scripts` → тесты «HMAC-подпись принята сервером», «ошибка скрипта, сервер не получил соединения», «файл вне проекта», «client.global виден обработчику ответа и следующему запросу» проходят.
- [ ] 3.3 Добавить `HttpExchange.pre_script`. Проверка: `cargo nextest run -p ide-http` → все тесты crate проходят.

## 4. Вызывающие (crate ide-host)

- [ ] 4.1 Команда отправки запроса применяет объединённую дельту. Проверка: `cargo nextest run -p ide-host -E 'test(http)'` → проходит.
- [ ] 4.2 MCP-инструмент возвращает `pre_script`, при отклонённом запросе `pre_globals` не применяется. Проверка: `cargo nextest run -p ide-host -E 'test(mcp)'` → тест «отклонённый запрос не меняет client.global» проходит.
- [ ] 4.3 «Convert to cURL and Copy» выполняет скрипт и отбрасывает изменения `client.global`. Проверка: `cargo nextest run -p ide-http --test file_body` → тест «подпись в команде cURL» проходит.
- [ ] 4.4 Прогнать линтеры. Проверка: `cargo clippy -p ide-http -p ide-host --all-targets -- -D warnings` и `cargo fmt --all --check` → без ошибок.

## 5. Интерфейс и документация (src/features/http-client, docs)

- [ ] 5.1 Пересобрать привязки. Проверка: `pnpm gen:bindings` → `git diff --stat src/bindings.ts` показывает только `preScript` и связанные типы.
- [ ] 5.2 Секция «Before request» во вкладке **Tests**, строки в `en.json` и `zh.json`. Проверка: `pnpm vitest run src/features/http-client` → тесты «вкладка Tests только со скриптом перед запросом» и «секция над результатами обработчиков» проходят.
- [ ] 5.3 Подсветка JavaScript в `< {% … %}`. Проверка: `pnpm vitest run src/features/http-client` → тест подсветки проходит.
- [ ] 5.4 Раздел «Pre-request scripts» в `docs/en/guide/http-client.mdx` и `docs/zh/guide/http-client.mdx`, убрать пункты из «Not supported», написать, что скрипт видит приватные переменные. Проверка: `npx mint broken-links` в `docs/` → без ошибок.
- [ ] 5.5 Проверить типы и линтер фронтенда. Проверка: `pnpm typecheck` и `pnpm lint` → без ошибок.

## 6. Проверка в приложении

- [ ] 6.1 Отправить запрос из примера design.md на тестовый сервер, который проверяет подпись. Проверка: ответ 200, в истории запрос с подставленной подписью.
- [ ] 6.2 Проверить вкладку **Tests** в Islands Light и Islands Dark и на узком окне. Проверка: скриншоты трёх состояний, длинная строка лога переносится, секции различимы с клавиатуры и в скринридере.
- [ ] 6.3 Прогнать e2e HTTP-клиента. Проверка: `pnpm e2e` для HTTP-клиента → проходит.

## 7. Завершение

- [ ] 7.1 Сверить `specs/http-pre-request-scripts/spec.md` с тем, что получилось после apply: список API, порядок переменных, тексты ошибок. Проверка: `openspec validate http-pre-request-scripts --strict` → valid, расхождений со сделанным нет.
- [ ] 7.2 Убрать из deltas историю («было → стало»), имена changes и пути к файлам. Проверка: `grep -n "было\|раньше\|прежн" openspec/changes/http-pre-request-scripts/specs -r` → пусто.
- [ ] 7.3 Перед archive убедиться, что в tasks.md нет `[ ]`. Проверка: `grep -n "\[ \]" openspec/changes/http-pre-request-scripts/tasks.md` → пусто.
