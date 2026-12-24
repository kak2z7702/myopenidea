# Удалённые и веб-окна получают диагностику без схлопывания

Тип — производительность. Нашли при статическом ревью снимка main. Путь подтверждён по коду; эффект не измеряли.

## Проблема

1. В локальном окне десктоп оборачивает приёмник событий в `coalescing_sink` (`src-tauri/src/state.rs:106`, `:126`; сама функция — `src-tauri/src/events.rs:81-141`). Повторные полные `Diagnostics` для одной пары `(path, source)` внутри окна в 16 мс схлопываются в последнее. Под этот всплеск написан игнорируемый бенчмарк `diagnostics_coalescing_benchmark` (`events.rs:453`).
2. В удалённом окне языковой сервер работает на сервере. `openidea-server` создаёт приёмник окна через `rpc::event_sink` (`crates/ide-host/src/bin/server.rs:411`) или `clients.sink` в режиме демона (`server.rs:505`). `PeerSink` (`crates/ide-host/src/rpc.rs:572-583`) сразу отправляет каждое событие отдельным JSON-RPC уведомлением по SSH или iroh.
3. На десктопе `ClientHandler::deliver` (`src-tauri/src/remote_dev.rs:687-714`) передаёт каждое пришедшее событие свежему `TauriSink`, а не в `coalescing_sink`.
4. В веб-режиме (`openidea-server --web`) `HubSink` (`crates/ide-host/src/web_server/mod.rs:239-290`) тоже шлёт каждое событие в WebSocket без схлопывания.
5. Здесь расходится: ровно тот случай, ради которого делали схлопывание (rust-analyzer или tsc заново публикуют диагностику по тысячам файлов), в удалённом и веб-окне идёт на полной скорости. Каждый промежуточный раунд проходит через сеть, парсинг JSON на десктопе и обработчики событий в webview.

Где именно проблема: схлопывание диагностики есть только в локальном приёмнике десктопа, а в путях сервера и удалённого окна его нет.

## Что меняем

- На сервере диагностика ждёт, пока в очереди клиента есть место, и заменяется более новой по тому же файлу и источнику. Остальные события идут сразу.
- Общий код схлопывания переносим из `src-tauri/src/events.rs` в `ide-host`, им пользуются настольная IDE и три серверных пути: stdio, демон и веб.
- Приём событий удалённого окна в настольной IDE не трогаем.
- Поведение описываем в новой спеке `remote-diagnostics`: раньше спека про это молчала.

Просто перенести нынешнюю функцию нельзя, причины в `design.md`.

## Не меняется

- Схлопываются только полные `Diagnostics` для одной пары `(path, source)`. Пока очередь клиента не перегружена, порядок относительно других событий прежний.
- Формат событий и протокол `openidea-server`.

## Критерий проверки

- Порт `diagnostics_coalescing_benchmark` на серверный приёмник: считаем уведомления, записанные в peer для всплеска 2000 файлов по 10 раундов, до и после.
- Вручную: удалённый Rust-проект с `cargo check` на сохранение; считаем уведомления `event` и пропуски кадров в UI. Не измеряли.

## Вне объёма

- Телефоны, подключённые к настольной IDE, и старые версии `openidea-server`.
- Размеры очередей и отключение клиента, который не читает.

## Открытые вопросы

Нет, решения приняты в `design.md`. На реальном медленном SSH-хосте разрыв не воспроизводили.

## Сверка 2026-12-22

Живо, польза средняя для удалённой разработки. Сверяли по upstream/main 87f5a2882, не воспроизводили.

- С #11463 и ограниченной очередью stdio у задачи появилась вторая сторона. Очередь клиента — 4096 слотов, каждое событие занимает хотя бы один (`crates/ide-jsonrpc/src/lib.rs:284-287`, `:326-345`; для веба `crates/ide-host/src/web_server/mod.rs:47-51`, `:197-219`). Переполнение не притормаживает, а отключает клиента. Всплеск диагностики на медленной сети может не только замедлить окно, но и оборвать связь.
- Ловушка для переноса: `MAX_PENDING_DIAGNOSTICS` тоже 4096 (`src-tauri/src/events.rs:46`). Если вынести функцию на сервер как есть, один сброс накопленного может занять всю очередь разом. Предел на сервере нужен заметно меньше, либо сброс порциями.
- Схлопывание убирает повторы одного файла, но не спасает от тысяч разных файлов за один раунд.
- Телефоны идут через `serve_scoped` с неограниченной очередью (`crates/ide-host/src/rpc.rs:395`), их не трогаем.
- Сюда перенесён пункт 1 из `review-core-minor-fixes`: в `coalescing_sink` событие клонируется, хотя принадлежит функции (`src-tauri/src/events.rs:104`).

Чем доказать: тест на `PeerSink` с читателем, который не вычитывает данные. 5000 разных файлов: до правки очередь переполняется и peer закрывается, после правки связь жива и доходит последнее состояние каждого файла.

## Текст для GitHub issue

Title: A burst of diagnostics disconnects a slow remote or web window

**Summary**

Local desktop windows wrap their event sink in `coalescing_sink`, which collapses repeated full-replacement `Diagnostics` for one `(path, source)` within 16 ms. The server-side sinks used by remote windows and `--web` tabs, and the desktop's delivery of remote events, have no such step, so diagnostic bursts go over the network and into the webview at full rate. Code path confirmed; impact not measured.

**Mechanism**

1. Local windows: `coalescing_sink` is applied in `src-tauri/src/state.rs:106`, `:126` (implementation `src-tauri/src/events.rs:81-141`; burst benchmark `diagnostics_coalescing_benchmark` at `events.rs:453`).
2. Remote windows: the server builds window sinks with `rpc::event_sink` (`crates/ide-host/src/bin/server.rs:411`) or `clients.sink` (`server.rs:505`). `PeerSink::emit` (`crates/ide-host/src/rpc.rs:572-583`) sends every event as its own JSON-RPC notification.
3. On the desktop, `ClientHandler::deliver` (`src-tauri/src/remote_dev.rs:687-714`) emits each event through a fresh `TauriSink`, bypassing `coalescing_sink`.
4. Web mode: `HubSink` (`crates/ide-host/src/web_server/mod.rs:239-290`) forwards every event to the WebSocket.
5. When rust-analyzer or tsc republishes diagnostics for thousands of files, every intermediate round crosses the link, is parsed on the desktop and handled in the webview.

**Expected vs actual**

- Expected: a client that keeps reading stays connected and ends up with the latest diagnostics.
- Actual: the 4097th unsent event disconnects it, whatever its size.

**Proposed fix**

- Diagnostics are full replacements, so the server can hold them while the client's outbound queue is more than half full and keep only the latest per `(path, source)`. Every other event is still sent at once.
- Share the coalescing code between the desktop sink and the three server sinks (stdio, daemon, web). Moving `coalescing_sink` as it is would not help: its 4096-key flush equals the whole 4096-slot queue, and any other event flushes everything.

**How to verify**

- Tests for the stdio, daemon and web paths: publish diagnostics for 5000 files while the client is not reading, then read. Before the fix the client is disconnected ("outbound queue full"); after it the connection stays open and the last state of every file arrives. Not run yet.

## Решение

Берём, координатор утвердил 2026-12-22. Как делаем, описано в `design.md`; прежние замечания из триажа учтены там.
