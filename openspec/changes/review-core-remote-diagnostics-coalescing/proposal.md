# Удалённые и веб-окна получают диагностику без схлопывания

Тип — производительность. Нашли при статическом ревью снимка main. Путь подтверждён по коду; эффект не измеряли.

## Проблема

1. В локальном окне десктоп оборачивает приёмник событий в `coalescing_sink` (`src-tauri/src/state.rs:101`, `:114-121`; сама функция — `src-tauri/src/events.rs:78-140`). Повторные полные `Diagnostics` для одной пары `(path, source)` внутри окна в 16 мс схлопываются в последнее. Под этот всплеск написан игнорируемый бенчмарк `diagnostics_coalescing_benchmark` (`events.rs:453`).
2. В удалённом окне языковой сервер работает на сервере. `openidea-server` создаёт приёмник окна через `rpc::event_sink` (`crates/ide-host/src/bin/server.rs:329`) или `clients.sink` в режиме демона (`server.rs:422`). `PeerSink` (`crates/ide-host/src/rpc.rs:452-458`) сразу отправляет каждое событие отдельным JSON-RPC уведомлением по SSH или iroh.
3. На десктопе `ClientHandler::deliver` (`src-tauri/src/remote_dev.rs:598-625`) передаёт каждое пришедшее событие свежему `TauriSink`, а не в `coalescing_sink`.
4. В веб-режиме (`openidea-server --web`) `HubSink` (`crates/ide-host/src/web_server/mod.rs:174-208`) тоже шлёт каждое событие в WebSocket без схлопывания.
5. Здесь расходится: ровно тот случай, ради которого делали схлопывание (rust-analyzer или tsc заново публикуют диагностику по тысячам файлов), в удалённом и веб-окне идёт на полной скорости. Каждый промежуточный раунд проходит через сеть, парсинг JSON на десктопе и обработчики событий в webview.

Где именно проблема: схлопывание диагностики есть только в локальном приёмнике десктопа, а в путях сервера и удалённого окна его нет.

## Что меняем

- Переносим `coalescing_sink` из `src-tauri/src/events.rs` в `ide-host` (или `ide-core`), чтобы им мог пользоваться сервер.
- На сервере оборачиваем им приёмники окон (`server.rs:329`, `:422`) и `HubSink` веб-режима. Это заодно экономит трафик.
- На десктопе тоже оборачиваем `deliver` для удалённого окна, один приёмник на окно, а не новый `TauriSink` на событие. Это нужно для событий от старых серверов.

## Не меняется

- Схлопываются только полные `Diagnostics` для одной пары `(path, source)`. Остальные события по-прежнему сначала сбрасывают накопленную диагностику и идут в исходном порядке.
- Формат событий и протокол `openidea-server`.

## Критерий проверки

- Порт `diagnostics_coalescing_benchmark` на серверный приёмник: считаем уведомления, записанные в peer для всплеска 2000 файлов по 10 раундов, до и после.
- Вручную: удалённый Rust-проект с `cargo check` на сохранение; считаем уведомления `event` и пропуски кадров в UI. Не измеряли.

## Открытые вопросы

- Схлопывание задерживает диагностику на 16 мс. Для удалённого окна это незаметно на фоне сети, но для телефонов (`mobile.sink`) мы не проверяли.
- Не просматривали, нет ли на сервере событий, которые полагаются на немедленную доставку диагностики (например, MCP-инструменты, ждущие диагностику).

## Текст для GitHub issue

Title: Remote and web windows get no diagnostics coalescing

**Summary**

Local desktop windows wrap their event sink in `coalescing_sink`, which collapses repeated full-replacement `Diagnostics` for one `(path, source)` within 16 ms. The server-side sinks used by remote windows and `--web` tabs, and the desktop's delivery of remote events, have no such step, so diagnostic bursts go over the network and into the webview at full rate. Code path confirmed; impact not measured.

**Mechanism**

1. Local windows: `coalescing_sink` is applied in `src-tauri/src/state.rs:101`, `:114-121` (implementation `src-tauri/src/events.rs:78-140`; burst benchmark `diagnostics_coalescing_benchmark` at `events.rs:453`).
2. Remote windows: the server builds window sinks with `rpc::event_sink` (`crates/ide-host/src/bin/server.rs:329`) or `clients.sink` (`server.rs:422`). `PeerSink::emit` (`crates/ide-host/src/rpc.rs:452-458`) sends every event as its own JSON-RPC notification.
3. On the desktop, `ClientHandler::deliver` (`src-tauri/src/remote_dev.rs:598-625`) emits each event through a fresh `TauriSink`, bypassing `coalescing_sink`.
4. Web mode: `HubSink` (`crates/ide-host/src/web_server/mod.rs:174-208`) forwards every event to the WebSocket.
5. When rust-analyzer or tsc republishes diagnostics for thousands of files, every intermediate round crosses the link, is parsed on the desktop and handled in the webview.

**Expected vs actual**

- Expected: remote and web windows get the same coalescing as local ones.
- Actual: only local windows do.

**Proposed fix**

- Move `coalescing_sink` into `ide-host` (or `ide-core`) and wrap the server's sink factories (`server.rs:329`, `:422`) and `HubSink`.
- Also wrap the desktop's delivery for remote windows (one cached sink per window) to cover older servers.

**How to verify**

- Port `diagnostics_coalescing_benchmark` to the server sink and count notifications written to the peer for a 2000 files × 10 rounds burst, before/after.
- Manual: remote Rust project with `cargo check` on save; count `event` notifications and UI frame drops. Not measured yet.

## Решение

- Решение: берём с поправкой. Сюда же сливается пункт про диагностику из `review-core-minor-fixes`.
- Приоритет: P2, сложность M
- Что поправить в proposal перед apply:
  - Перенести существующее объединение за 16 мс в `ide-host` и применить на сервере после записи диагностики в хранилище. Сохранить предел 4096 ключей, принудительную отправку перед другими событиями и порядок.
  - Включить устранение лишней копии (`event.clone()` в очереди) из `review-core-minor-fixes`.
  - Не получить двойное ожидание на сервере и десктопе. Клиентский вариант для старых серверов добавлять отдельно при подтверждённой необходимости.
  - Пути: stdio через `PeerSink`, демон через `WindowSink` (`clients.rs:155–156,179–190,229–232`), веб через `HubSink`, удалённый десктоп передаёт события напрямую.
  - Файлы: `crates/ide-host/src/{lib.rs,bin/server.rs,web_server/mod.rs}`, новый общий модуль в `ide-host`, `src-tauri/src/{events.rs,state.rs}`, опционально `src-tauri/src/remote_dev.rs`.
- Порядок и зависимости: после `review-core-remote-channel-leak` в части клиента (`remote_dev.rs`), серверную часть можно параллельно. `coalescing_sink` и её тесты параллельно с `review-core-minor-fixes` не редактировать. `lib.rs` также трогает `review-core-close-window-edit-lock` (разные участки). С `review-net-ws-unbounded-queue` согласовать ограничение очередей и порядок. Последняя в очереди по плану Codex.
- Не проверено: как часто повторяются публикации одинакового `(path, source)` за интервал, экономия трафика, влияние на телефоны и MCP.
