# Замечать зависший языковой сервер и ограничить его очередь исходящих сообщений

Тип — стабильность. Нашли при статическом ревью main. Путь в коде подтверждён, рост памяти мы не измеряли.

## Проблема

1. `LspManager` запускает сервер через `Peer::spawn` (`crates/ide-lsp/src/launch.rs:149`), тот вызывает `spawn_framed`, а он `Peer::start` с `write_timeout = None` (`crates/ide-jsonrpc/src/lib.rs:459-513`, вызов на `lib.rs:499`). При `None` у пира нет `write_slots`, а очередь `out` — `mpsc::unbounded_channel` (`lib.rs:630-634`, `enqueue` на `lib.rs:297-315`).
2. Сервер перестаёт читать stdin: дедлок, JVM в долгом full GC, бесконечный цикл в главном потоке. Буфер пайпа ОС заполняется, и задача-писатель навсегда встаёт в `writer.write_all` (`lib.rs:403`, цикл писателя на `lib.rs:649-690`). Таймаута у этой записи нет.
3. Редактор продолжает работать как обычно. На каждое изменение `sync_change` вызывает `run.peer.notify("textDocument/didChange", …)` (`crates/ide-lsp/src/lib.rs:2202`). Для сервера с полной синхронизацией каждое сообщение несёт весь текст документа. Каждый запрос, который упал по таймауту (`call`, `lib.rs:2482-2485`), при сбросе `PendingGuard` добавляет ещё `$/cancelRequest` (`crates/ide-jsonrpc/src/lib.rs:886-893`). Всё это копится в неограниченной очереди.
4. Здесь расходится: процесс жив, поэтому `peer.closed()` не срабатывает и `on_instance_closed` не вызывается. Запросы функций по одному падают через 5–30 с, очередь растёт (оценка навскидку: документ 1 МБ на несколько тысяч нажатий даёт гигабайты), пока пользователь сам не перезапустит сервер. Статуса «не отвечает» нет: поиск `unresponsive|not responding|watchdog|hung` по `crates/ide-lsp/src` и `crates/ide-jsonrpc/src` ничего не нашёл.

Где именно проблема: для запущенных процессов у пира нет ни лимита очереди, ни таймаута записи, и ничто не следит, отвечает ли сервер.

## Что меняем

- Считаем подряд идущие таймауты запросов на экземпляр (или время без прочитанных байтов при ожидающих запросах). После порога показываем в статусе сервера «не отвечает» и предлагаем или делаем перезапуск по уже существующему пути падения: `kill()`, дальше `on_closed` и backoff.
- Ограничиваем исходящую очередь для запущенных процессов: даём `Peer::spawn` таймаут прогресса записи, как у `connect_bounded` (`lib.rs:602-613`). Если запись не продвигается, скажем, 60 с, закрываем транспорт.
- Пока писатель стоит, схлопываем идущие подряд полнотекстовые `didChange` одного URI в последний.

Пороги (N таймаутов, 60 с) — открытый вопрос, их выбираем при взятии в работу.

## Не меняется

- TCP-подключения через `connect_bounded` и их текущие лимиты.
- Таймауты отдельных запросов функций.
- Логика backoff и «Crashed repeatedly» после падений.

## Критерий проверки

Mock-сервер в `crates/ide-lsp/tests/integration/mock_server.rs`, который после `initialize` перестаёт читать stdin. Вносим 1000 правок в документ на 1 МБ и проверяем, что сервер помечен как не отвечающий (или перезапущен), а объём байтов в очереди ограничен. Тест не писали, память не измеряли.

## Открытые вопросы

- Что делать по умолчанию: перезапускать сам или только показывать статус и кнопку перезапуска? Это поведение по умолчанию, значит, по правилам проекта нужно решение мейнтейнера (`needs-decision`).
- Какой таймаут записи не даст ложных срабатываний на тяжёлых серверах (jdtls при импорте, rust-analyzer на первой индексации)? Не проверяли.
- Схлопывание `didChange` трогает только полную синхронизацию; для инкрементальной правки схлопывать нельзя без пересборки диапазонов. Оставляем инкрементальную как есть?

## Сверка 2026-12-22

Сверяли с upstream/main 87f5a2882 чтением кода, ничего не запускали.

- Живой: `Peer::start` для запущенных процессов по-прежнему получает `write_timeout = None`, а очередь — `mpsc::unbounded_channel` (`crates/ide-jsonrpc/src/lib.rs:703-722`). Ограничение из #10333 действует только для `connect_bounded`. #11248 касается остановки серверов при выходе демона, а не зависания в работе.
- Польза средняя: случается редко, но пользователь теряет языковые функции без объяснения, а память растёт. Сложность M, риск средний из-за ложных срабатываний.
- Без решения мейнтейнера не начинаем: перезапускать самим или только показывать статус.

## Текст для GitHub issue

Title: LSP: a hung language server is never detected and its outbound queue grows without bound

**Summary**

When a language server stops reading its stdin while its process stays alive, the IDE never notices. The writer task blocks forever and every later `didChange` and `$/cancelRequest` piles up in an unbounded queue until the user restarts the server by hand. Confirmed by reading the code; memory growth was not measured.

**Mechanism**

1. Language servers are started through `Peer::spawn` (`crates/ide-lsp/src/launch.rs:149`), which calls `start(..., write_timeout = None)` (`crates/ide-jsonrpc/src/lib.rs:459-513`). With `None`, `write_slots` is `None` and `out` is an `mpsc::unbounded_channel` (`lib.rs:630-634`, `enqueue` at `lib.rs:297-315`).
2. The server stops reading stdin (deadlock, long JVM GC pause, busy loop). The OS pipe buffer fills and the writer task blocks in `writer.write_all` (`lib.rs:403`, writer loop `lib.rs:649-690`) with no timeout.
3. Every edit still calls `run.peer.notify("textDocument/didChange", …)` (`crates/ide-lsp/src/lib.rs:2202`); for full-sync servers each message carries the whole document. Every request that times out (`crates/ide-lsp/src/lib.rs:2482-2485`) adds a `$/cancelRequest` via `PendingGuard::drop` (`crates/ide-jsonrpc/src/lib.rs:886-893`). All of it goes into the unbounded queue.
4. The process is alive, so `peer.closed()` never resolves and the crash path never runs. Each feature request fails after its 5–30 s timeout while the queue keeps growing. There is no "not responding" state: grepping `unresponsive|not responding|watchdog|hung` in `crates/ide-lsp/src` and `crates/ide-jsonrpc/src` finds nothing.

**Expected vs actual**

- Expected: a server that stops consuming input is reported as not responding (and restarted or offered a restart); memory used for its queue stays bounded.
- Actual: no status change, requests silently time out, outbound queue grows without limit.

**Proposed fix**

- Track consecutive request timeouts per instance (or time without read progress while requests are pending). Past a threshold, report the server as not responding and restart it (or offer to) through the existing crash path (`kill()`, then `on_closed` and backoff).
- Give spawned servers a write-progress timeout, as `connect_bounded` already has (`lib.rs:602-613`), closing the transport when a write makes no progress for e.g. 60 s.
- Coalesce consecutive full-text `didChange` messages for the same URI while the writer is blocked.

Whether the IDE restarts automatically or only shows a status is a default-behaviour choice and needs a maintainer decision.

**How to verify**

A mock server in `crates/ide-lsp/tests/integration/mock_server.rs` that stops reading stdin after `initialize`; apply 1000 edits to a 1 MB document and assert the server is reported as not responding (or restarted) and that queued bytes stay bounded. Not written; memory growth not measured.

## Решение

- Решение: ждёт мейнтейнера (needs-decision), рекомендуем вариант 3 ниже
- Приоритет: P1, сложность M
- Что поправить в proposal перед apply: не включать механически connect_bounded: его лимит 256 МиБ меньше возможной пачки из 300 файлов по 1 МиБ, и переполнение сейчас рвёт соединение. Для других потребителей spawn_framed (включая агентов) сохранить текущую политику. Проверить повторные зависания с учётом record_crash (три перезапуска, счётчик сбрасывается после 180 секунд стабильной работы).
- Порядок и зависимости: последним в цепочке LSP: minor №2 (слит в transient-open), потом review-lsp-transient-open-under-docs-lock, потом этот. Сначала согласовать API очереди сообщений, затем включать лимиты. Общие файлы: ide-jsonrpc/src/lib.rs (с review-net-minor-fixes, review-net-ws-unbounded-queue и LSP minor №4), ide-lsp/src/server.rs. При новом статусе: ide-core/src/event.rs, src/bindings.ts (только генератором), locales en.json и zh.json.
- Не проверено: безопасные пороги для jdtls и rust-analyzer.

### Принятое решение

- Вариант: статус по таймаутам, restart по остановке записи (вариант 3 из разбора Codex). Варианты 1 (только статус и ручной restart) и 2 (restart после нескольких таймаутов запросов) отклонены: первый не восстанавливает сервер, второй даёт ложные перезапуски при тяжёлом импорте.
- Начальные пороги для проверки: после 3 последовательных таймаутов за 60 секунд без успешного ответа показывать «Не отвечает» и существующее действие Restart (отменённые запросы не считать); после 120 секунд без прогресса активной записи автоматически завершать экземпляр через существующий crash и backoff (не применять к просто отсутствующим ответам; initialize timeout 300 секунд оставить); очередь ограничить по байтам, начать проверку с 256 МиБ, массовые didOpen подавать дозированно вне `docs`; объединять только соседние полнотекстовые изменения одного URI без промежуточных запросов, инкрементальные сохранять по порядку.
- Почему: есть и восстановление, и независимый сигнал неисправности транспорта; не противоречит CLAUDE.md проекта.
- Что подтвердить мейнтейнеру: автоматический перезапуск сервера по остановке записи, новый статус «Не отвечает» (нужен needs-decision, тексты en и zh), пороги 3 таймаута за 60 секунд, 120 секунд и 256 МиБ.
