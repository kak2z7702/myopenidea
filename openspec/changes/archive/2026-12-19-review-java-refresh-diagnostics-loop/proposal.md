# После обновления проекта jdtls по одному запросу перепроверяет диагностику каждого закрытого файла

Тип — производительность. Нашли при статическом ревью main. Цикл и отсутствие проверки поколения видны в коде, длительность на реальном проекте не измеряли и не воспроизводили.

## Проблема

1. jdtls присылает `language/status` типа `ProjectStatus` (смена POM, синхронизация Maven, другие профили). `java_projects_updated` (`crates/ide-lsp/src/jdtls.rs:833-845`) зовёт `refresh_java_diagnostics(server, run, true)`. Из `java_import_ready` (`jdtls.rs:754-756`) тот же вызов идёт, если изменились настройки компилятора или есть закрытые Java-файлы с диагностикой.
2. `refresh_java_diagnostics` (`jdtls.rs:794-826`) собирает адреса всех открытых Java-документов сервера. При `include_closed = true` добавляет все Java-пути из `server.diagnostics_snapshot()`. В снимке лежат файлы, у которых сейчас есть диагностика (пустые списки из карты убираются), и предупреждения тоже считаются.
3. Для каждого адреса по очереди, строго последовательно, шлёт `workspace/executeCommand` с `java.project.refreshDiagnostics(uri, "thisFile", false)` и ждёт ответ до `COMMAND_TIMEOUT` = 120 с (`jdtls.rs:50`).
4. Здесь расходится: в большом модуле с тысячами файлов с предупреждениями это тысячи последовательных запросов, и каждый запускает проверку в jdtls, который только что закончил импорт и сборку. Если jdtls занят, один вызов может занять до 120 с, а весь цикл тянуться часами.
5. Внутри цикла нет проверки поколения (`server.running_gen(generation)`), и новое обновление проекта цикл не отменяет. После перезапуска сервера цикл продолжает слать запросы в уже мёртвое соединение и ждать таймауты. `run` берётся один раз в начале.

Где именно проблема: цикл по всем закрытым файлам с диагностикой идёт последовательно, без ограничения числа и без проверки, что сервер ещё тот же.

Соседний change `review-lsp-stale-generation-notifications` про другое: он закрывает поздние уведомления от остановленного экземпляра (`handler.rs`, `server.rs`). Этот цикл он не затрагивает.

## Что меняем

- Закрытые файлы перепроверяем только когда изменился classpath, и ограничиваем число (например, сначала 200 файлов с ошибками).
- На каждой итерации проверяем `server.running_gen(generation)` и выходим, если экземпляр сменился. Для этого `refresh_java_diagnostics` должен получить поколение параметром.
- При новом обновлении проекта прерываем предыдущую задачу перепроверки.

## Не меняется

- Перепроверка открытых документов после обновления проекта.
- Команда jdtls `java.project.refreshDiagnostics` и её аргументы.
- Порядок: сначала generated-sources, потом обновление токенов и наследования, потом диагностика.

## Критерий проверки

- Юнит-тест с управляемым mock-сервером: после смены поколения посреди цикла новые запросы не уходят. Не писали.
- Замер: в проекте примерно с 2000 файлов с предупреждениями запускаем переимпорт Maven и считаем запросы `refreshDiagnostics` в логе LSP, до и после. Не измеряли.
- `language_smoke` для Java на фикстуре: диагностика закрытых файлов после обновления проекта не залипает. Не запускали.

## Открытые вопросы

- Какое число закрытых файлов считать разумным пределом, не измеряли.
- Нужно ли вообще перепроверять закрытые файлы, или достаточно открытых: зависит от того, что jdtls публикует сам после смены classpath. Не проверяли.
- Как это согласуется с порядком блокировок, который `review-lsp-stale-generation-notifications` предлагает единым (docs, потом `server.state`): сам цикл блокировок на `state` не держит, но берёт `docs` в начале.

## Решение

- Решение: берём.
- Приоритет P2, сложность S (наша оценка).
- Общие файлы: `crates/ide-lsp/src/jdtls.rs` (участок `refresh_java_diagnostics` и два его вызова). С `review-lsp-stale-generation-notifications` общих файлов нет, но оба меняют работу с поколением, стоит делать в одном порядке.

## Текст для GitHub issue

Title: jdtls: after every project update, closed Java files are re-diagnosed one request at a time with no generation check

**Summary**

After each `ProjectStatus` from jdtls, `refresh_java_diagnostics` sends `java.project.refreshDiagnostics` for every closed Java file that currently has diagnostics, strictly one after another with a 120 s timeout each, and never checks whether the server instance is still the current one. Found by code reading; suspected impact, not reproduced.

**Mechanism**

1. `java_projects_updated` (`crates/ide-lsp/src/jdtls.rs:833-845`) calls `refresh_java_diagnostics(.., include_closed = true)`; `java_import_ready` (`jdtls.rs:754-756`) does too in some cases.
2. `refresh_java_diagnostics` (`jdtls.rs:794-826`) collects all open Java documents plus every Java path in `server.diagnostics_snapshot()` (files that currently have diagnostics; warnings count).
3. It awaits one `workspace/executeCommand` `java.project.refreshDiagnostics(uri, "thisFile", false)` per URI, sequentially, each with `COMMAND_TIMEOUT` = 120 s (`jdtls.rs:50`).
4. The URI list can have thousands of entries, and each request triggers validation in a jdtls that has just finished an import or build.
5. There is no `server.running_gen(generation)` check inside the loop and a newer update does not cancel the running one. After a restart the loop keeps issuing requests to the dead connection, each waiting for its timeout.

**Expected vs actual**

- Expected: bounded work after a project update; the loop stops when the server instance is gone or a newer update starts.
- Actual: one serial request per closed file with diagnostics, potentially for a very long time.

**Proposed fix**

- Refresh closed files only when the classpath changed, capped (for example the first 200 files with errors).
- Pass the generation in and check `server.running_gen(generation)` per iteration.
- Cancel the previous refresh task when a new update arrives.

**How to verify**

Not measured, not reproduced. Suggested: in a project with about 2000 files that carry warnings, trigger a Maven reimport and count `refreshDiagnostics` requests in the LSP log before and after; add a mock-server test that changes the generation mid-loop and asserts no further requests are sent. Java `language_smoke` should be run as a regression check. None of this was run for this issue.
