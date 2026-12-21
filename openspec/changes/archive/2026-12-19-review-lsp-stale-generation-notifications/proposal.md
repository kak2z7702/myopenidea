# Не принимать уведомления от уже остановленного экземпляра языкового сервера

Тип — исправление. Нашли при статическом ревью main. Отсутствие проверки поколения видно в коде, саму гонку мы не воспроизводили.

## Проблема

1. Процесс языкового сервера пишет сообщения в stdout. Задача-читатель `Peer` разбирает каждое и кладёт его в канал `std::sync::mpsc`. Отдельный поток `jsonrpc-notify` вынимает их по одному и зовёт обработчик (`crates/ide-jsonrpc/src/lib.rs:696-725`).
2. Сервер падает или мы его перезапускаем. Читатель доходит до EOF и отменяет `reader_done`. Супервизор (`crates/ide-jsonrpc/src/lib.rs:518-543`) ждёт stderr и `reader_done` не дольше `OUTPUT_DRAIN` = 1 с и зовёт `mark_closed`. Очередь потока уведомлений он не ждёт.
3. `Server::on_closed` или `Server::end_stop` (`crates/ide-lsp/src/server.rs:572-616`) вызывает `queue_cleanup` (`server.rs:685-708`). Тот один раз забирает все задачи прогресса (`take_progress`) и все пути с диагностикой (`take_diagnostic_paths`) и шлёт в UI пустые Diagnostics и завершённые Task.
4. Поток уведомлений тем временем ещё разбирает хвост сообщений умершего экземпляра. `Receiver::recv` продолжает отдавать уже положенные сообщения и после того, как отправитель закрыт. Хвост бывает длинным, если впереди большие пачки `publishDiagnostics`.
5. Из хвоста приходит `$/progress` с `kind: begin`. `ClientHandler::on_notification` (`crates/ide-lsp/src/handler.rs:796-805`) без проверок отдаёт его в `progress` (`handler.rs:154-278`). Тот вставляет запись в `server.progress`, шлёт Task в UI и запускает `watch_progress`. Здесь расходится: экземпляр уже не живой, а запись живёт у `Server`, общего для всех поколений.
6. `watch_progress` (`handler.rs:284-306`) на первом же проходе видит `!server.is_live(generation)` и выходит. Пометить запись зависшей или убрать её больше некому, а `queue_cleanup` уже отработал.
7. `Server::is_busy()` (`server.rs:839-841`) теперь возвращает true всё время жизни следующего экземпляра. Статус висит на Busy, `wait_idle` и `wait_indexed` ждут до таймаута, пустой результат поиска использований помечается как `ReferencesIncomplete::Indexing` (`crates/ide-lsp/src/scope.rs:83`). В UI висит строка задачи, которая никогда не закончится.
8. Так же из хвоста приходит `textDocument/publishDiagnostics`. `publish_diagnostics` (`handler.rs:401-483`) смотрит на поколение только чтобы прочитать ограничения (`handler.rs:403`) и дальше вызывает `set_diagnostics` и `emit_diagnostics`. Если новый экземпляр этот файл больше не опубликует (файл закрыт или удалён), его проблемы остаются в Problems до следующего перезапуска.

Где именно проблема: уведомления разбираются без проверки, что их экземпляр ещё текущий, а уборка из шага 3 выполняется один раз.

## Что меняем

- В `ClientHandler::on_notification` отбрасываем уведомления (кроме логов вроде `window/logMessage`) от поколения, которое уже не живое. Проверку делаем под тем же замком состояния, что и `on_closed` / `end_stop`, например через помощник `Server::with_live_generation(gen, || ...)` по образцу `with_running_generation` (`server.rs:493`). Иначе уведомление может проскочить между проверкой и уборкой.
- Как дополнение можно заставить супервизор дождаться, пока поток уведомлений разберёт очередь (токен `notify_done` по выходу из цикла), с тем же лимитом `OUTPUT_DRAIN`. Решаем при взятии в работу.

## Не меняется

- Порядок доставки уведомлений, запросов и ответов внутри одного экземпляра.
- Поведение живого экземпляра: прогресс, диагностика, `watch_progress` и пометка зависших задач.
- Логи сервера (`window/logMessage`, stderr) по-прежнему попадают в вывод, в том числе от умершего экземпляра: они нужны для отчёта о падении.

## Критерий проверки

Интеграционный тест на mock-сервере (`crates/ide-lsp/tests/integration/mock_server.rs` уже умеет падения): сервер шлёт большую пачку диагностики, затем `$/progress begin` и `publishDiagnostics` для закрытого файла и сразу выходит. После перезапуска `servers()` показывает Ready, а не Busy, а у закрытого файла нет диагностики. Тест не писали и не гоняли.

## Открытые вопросы

- Гонку мы не воспроизводили: насколько часто хвост переживает `mark_closed` на реальных серверах, не проверяли.
- Какие ещё уведомления, кроме логов, нужно пропускать от мёртвого поколения? Навскидку `window/showMessage` с ошибкой падения полезен пользователю, но не проверяли.
- Нужна ли вторая часть (ожидание очереди в супервизоре), если первая уже закрывает гонку?

## Текст для GitHub issue

Title: LSP: late notifications from a retired server instance leave a stuck "Busy" task and ghost diagnostics

**Summary**

Notifications that a language server instance sent just before it crashed or was restarted can be dispatched after the instance has been cleaned up. A late `$/progress begin` then keeps the server "Busy" for the whole life of the next instance, and a late `publishDiagnostics` can leave problems in the Problems view that nobody clears. Found by code reading; the missing generation check is confirmed in code, the race itself was not reproduced.

**Mechanism**

1. The `Peer` reader task parses each message and pushes it into a `std::sync::mpsc` channel; the `jsonrpc-notify` thread handles them one by one (`crates/ide-jsonrpc/src/lib.rs:696-725`).
2. The server exits or is restarted. The reader hits EOF and cancels `reader_done`; the supervisor (`crates/ide-jsonrpc/src/lib.rs:518-543`) waits at most `OUTPUT_DRAIN` (1 s) for stderr and the reader, then calls `mark_closed`. It does not wait for the notification queue to drain.
3. `Server::on_closed` / `end_stop` run `queue_cleanup` (`crates/ide-lsp/src/server.rs:685-708`) once: progress entries and diagnostic paths are taken and cleared in the UI.
4. The notification thread is still working through the dead instance's backlog (`Receiver::recv` keeps returning queued messages after the sender is dropped).
5. A queued `$/progress` `begin` reaches `ClientHandler::progress` (`crates/ide-lsp/src/handler.rs:154-278`) through `on_notification` (`handler.rs:796-805`) without any `is_live(generation)` check. A new `Progress` entry is inserted into the shared `Server`, a Task event is emitted, and `watch_progress` is spawned.
6. `watch_progress` (`handler.rs:284-306`) sees `!server.is_live(generation)` on its first sweep and returns, so the entry is never marked stalled or removed.
7. `Server::is_busy()` (`server.rs:839`) returns true for the whole life of the next instance: status stays "Busy", `wait_idle` / `wait_indexed` run to their timeouts, and empty reference results are flagged `ReferencesIncomplete::Indexing` (`crates/ide-lsp/src/scope.rs:83`). The task row never ends.
8. A queued `textDocument/publishDiagnostics` goes through `publish_diagnostics` (`handler.rs:401-483`), which only uses the generation to read restrictions (`handler.rs:403`), and is stored and emitted. Diagnostics of a file the new instance never republishes (closed or deleted) stay until the next restart.

**Expected vs actual**

- Expected: once an instance is retired, nothing it sent changes the server's progress or diagnostics.
- Actual: late notifications from the retired instance are applied after the one-time cleanup.

**Proposed fix**

- In `ClientHandler::on_notification`, drop every notification except logging when `!self.server.is_live(self.generation)`. Do the check under the same state lock that `on_closed` / `end_stop` take (for example a `Server::with_live_generation(gen, || ...)` helper like `with_running_generation`), so a notification cannot slip in between the check and the cleanup.
- Optionally, have the supervisor wait (bounded by `OUTPUT_DRAIN`) for the notification thread to drain before `mark_closed`.

**How to verify**

A mock-server integration test (`crates/ide-lsp/tests/integration/mock_server.rs`) that sends a large diagnostics batch, then `$/progress begin` and `publishDiagnostics` for a closed file, and exits immediately. After the restart, `servers()` reports Ready (not Busy) and the closed file has no diagnostics. Not written or run yet; the race has not been reproduced on a real server.

## Решение

- Решение: берём с поправкой
- Приоритет: P1, сложность M
- Что поправить в proposal перед apply: блокировку целого обработчика не делать, она опасна: emit (:765) и refresh_busy_status (:802) повторно берут `state`, а обработчик диагностики обращается к `docs`, при том что sync_change под `docs` вызывает server.running(). Вместо этого: подготовить данные вне `state`, коротко и атомарно проверить поколение, изменить состояние и поставить события в очередь, публиковать после освобождения блокировки. Учесть Starting, experimental/serverStatus и побочные эффекты window/logMessage. Ожидание опустошения очереди в supervisor не нужно для корректности. Нужен тест с управляемой задержкой старого уведомления.
- Порядок и зависимости: до review-lsp-minor-fixes пункта 3 (общие server.rs, handler.rs, pull.rs). Согласовать порядок публикации и очистки диагностики с review-core-remote-diagnostics-coalescing. Единый порядок блокировок: docs, потом server.state. Риск высокий.
- Не проверено: частота гонки не измерялась.
