# Удалённая разработка: потоковые каналы на десктопе не освобождаются

Тип — исправление (утечка памяти и ресурсов). Нашли при статическом ревью снимка main. Путь подтверждён по коду; рост памяти не измеряли.

## Проблема

1. Пользователь в удалённом окне запускает потоковую команду, например Find in Files (`search_start`, её зовут `src/platform/textSearch.ts:35`, `src/features/code-insight/candidates.ts:38`, `src/features/todo/store.ts:80`). Фронтенд кодирует аргументы-каналы в `{ $channel: id }` (`src/platform/remote.ts:53-68`) и вызывает десктопную команду `remote_invoke`.
2. `remote_invoke` на десктопе (`src-tauri/src/remote_dev.rs:1978-2018`) для каждого аргумента `$channel` регистрирует запись в `Connection.channels` через `open_channel` (`remote_dev.rs:289-293`). Запись держит замыкание с клоном Tauri-канала `onChannel`.
3. Сервер оборачивает канал команды в `ChannelDropGuard` (`crates/ide-host/src/rpc.rs:97-106`, `:153-167`). Когда команда закончила стримить и отпустила канал, guard шлёт `ChannelSignal::End(id)`.
4. Здесь расходится: `peer_channel_sink` (`rpc.rs:170-178`), через который идут stdio- и daemon-подключения, пересылает только `Data`, а `End` молча выбрасывает. Десктоп так и не узнаёт, что канал закрыт.
5. `remote_invoke` удаляет запись сам только для жёстко заданных «конечных» каналов: `db_execute_stream` (`onProgress`), `vcs_watch_commit_messages`, `docker_*`, `gh_*` (`remote_dev.rs:1993-2018`), и только одну такую запись на вызов.
6. Итог: каждый поиск, сканирование TODO, поиск ссылок и т. п. оставляет запись в `Connection.channels` на всё время подключения. Запись держит Tauri-канал, а через него — JS-колбэк в webview (`onChannel` в `src/platform/remote.ts:84-85`), который замыкает карту `channels` с объектами `Channel` фичи и их обработчиками. Удалённые сессии живут днями, память десктопа и webview растёт. Команд с аргументом `Channel<…>` в `crates/ide-host/src/ops` много (25 файлов, точное число команд не пересчитывали).
7. Для сравнения, веб-режим это делает правильно: сервер шлёт `ChannelEnd` (`crates/ide-host/src/web_server/mod.rs:982-984`), а браузер закрывает канал (`src/platform/webBridge.ts:469-471`).

Где именно проблема: `peer_channel_sink` теряет `ChannelSignal::End`, поэтому десктоп не может освободить запись канала.

## Что меняем

- `peer_channel_sink` пересылает `ChannelSignal::End(id)` новым уведомлением, например `channel_end { id }`.
- `ClientHandler::on_notification` на десктопе по этому уведомлению удаляет запись из `Connection.channels`. Вместе с записью уходит клон Tauri-канала.
- Старый сервер `channel_end` не пришлёт. Оставляем текущее удаление конечных каналов как запасной путь и сообщаем о новой возможности через `PROTOCOL_VERSION` (сейчас 5, `rpc.rs:36`) или в `initialize`.
- Попутно смотрим, нельзя ли веб-мосту и удалённому пути пользоваться одним кодом, чтобы они снова не разошлись.

## Не меняется

- Содержимое и порядок данных в каналах.
- Поведение веб-режима (`openidea-server --web`).
- Работа десктопа со старым сервером: утечка там останется, но ничего не сломается.

## Критерий проверки

- Тест в `src-tauri` или в `ide-host` с петлевым `Peer`: потоковая команда, которая закрывает канал; после неё `Connection.channels.len()` возвращается к прежнему значению.
- Вручную: в удалённом окне 200 раз запустить Find in Files и сравнить кучу webview и RSS десктопа до и после фикса. Не измеряли.

## Открытые вопросы

- Освобождает ли сам Tauri колбэк в webview, когда Rust отпускает `Channel`, мы не проверяли. От этого зависит, уйдёт ли утечка в webview целиком.
- Фронтенд снимает регистрацию колбэков фичи только для `db_execute_stream`, `vcs_watch_commit_messages` и `docker_*` (`src/platform/remote.ts:72-82`), а бэкенд считает конечными ещё и `gh_*`. Это расхождение стоит закрыть в том же фиксе.
- Новое уведомление меняет протокол `openidea-server`. По `openspec/config.yaml` это поведение проекта, и когда change возьмут в работу, понадобится delta. Сейчас стоит `skip_specs: true`, потому что это только proposal.

## Текст для GitHub issue

Title: Remote development: streaming channels are never released on the desktop

**Summary**

In a remote window every streaming command (Find in Files, TODO scan, references, …) registers a channel entry in `Connection.channels` on the desktop. The server sends `ChannelSignal::End` when the command drops its channel, but the stdio/daemon transport discards it, so the desktop keeps the entry, its Tauri channel and the webview callbacks for the lifetime of the connection. Confirmed by code; memory growth not measured.

**Mechanism**

1. A remote window calls a streaming command, e.g. `search_start` (`src/platform/textSearch.ts:35`). `remoteInvoke` encodes channel arguments as `{ $channel: id }` (`src/platform/remote.ts:53-68`) and calls the desktop `remote_invoke`.
2. `remote_invoke` (`src-tauri/src/remote_dev.rs:1978-2018`) calls `open_channel` (`remote_dev.rs:289-293`) for each `$channel`, storing a closure that holds a clone of the Tauri `onChannel`.
3. On the server, `Call::channel` wraps the emitter in `ChannelDropGuard` (`crates/ide-host/src/rpc.rs:97-106`, `:153-167`), which emits `ChannelSignal::End(id)` on drop.
4. `peer_channel_sink` (`rpc.rs:170-178`) forwards only `ChannelSignal::Data`; `End` is dropped.
5. `remote_invoke` removes only hard-coded finite channels (`db_execute_stream` `onProgress`, `vcs_watch_commit_messages`, `docker_*`, `gh_*`), and at most one per call (`remote_dev.rs:1993-2018`).
6. Every other streaming call leaves an entry behind. Each entry keeps the Tauri channel and, through `onChannel` (`src/platform/remote.ts:84-85`), the feature's `Channel` objects and handlers.
7. Web mode already does this right: the server sends `ChannelEnd` (`crates/ide-host/src/web_server/mod.rs:982-984`) and the browser ends the channel (`src/platform/webBridge.ts:469-471`).

**Expected vs actual**

- Expected: once the server ends a channel, the desktop drops its entry.
- Actual: entries accumulate for the whole remote session, growing desktop and webview memory.

**Proposed fix**

- Forward `ChannelSignal::End(id)` from `peer_channel_sink` as a new notification (e.g. `channel_end { id }`), and remove the entry in `ClientHandler::on_notification`.
- Keep the current finite-channel removal as a fallback for older servers; bump `PROTOCOL_VERSION` (currently 5, `rpc.rs:36`) or advertise the capability in `initialize`.
- Also align the frontend list of finite commands (`src/platform/remote.ts:72`, no `gh_*`) with the backend one.

**How to verify**

- Test with a loopback `Peer`: run a streaming command that ends its channel and assert `Connection.channels.len()` returns to its previous value.
- Manual: run Find in Files 200 times in a remote window and compare webview heap and desktop RSS before/after. Not measured yet.
- Not checked: whether Tauri itself unregisters the JS callback when the Rust `Channel` is dropped.

## Решение

- Решение: берём с поправкой
- Приоритет: P1, сложность M
- Что поправить в proposal перед apply:
  - `peer_channel_sink:170–178` игнорирует `End`, десктоп оставляет запись в `Connection.channels`. Передавать `channel_end` и удалять каждый зарегистрированный канал, включая не востребованные командой при ошибке авторизации или валидации. Образец: `web_server/mod.rs:991–1003`. Долгоживущие подписки сохранять до фактического `End`.
  - Не повышать `PROTOCOL_VERSION` ради совместимого уведомления: `remote_dev.rs:1042` отвергает несовпадающие версии, старый клиент неизвестные уведомления игнорирует. Совместимость со старым сервером сохранить, освобождение JS-регистраций согласовать, включая `gh_*`.
  - Нужна OpenSpec delta протокола. Тесты: успешные вызовы, ошибки до открытия канала, несколько каналов, подписки, переподключение.
  - Файлы: `crates/ide-host/src/rpc.rs`, `src-tauri/src/remote_dev.rs`, `src/platform/remote.ts`, тесты RPC и клиентского моста.
- Порядок и зависимости: перед клиентскими изменениями `review-core-remote-diagnostics-coalescing` (`remote_dev.rs`), серверную часть диагностики можно параллельно. Согласовать с `review-net-ws-unbounded-queue` (доставка `ChannelEnd`, порядок), `review-net-ssh-dead-link-detection` (очистка каналов при разрыве, `remote_dev.rs`), `review-net-minor-fixes` (тот же `remote_dev.rs`, параллельно можно), `review-feat-a-remote-reconnect-single-flight` (освобождение после reconnect). Вторая волна по плану Codex (шаг 2).
- Не проверено: удержание JS-кучи и размер роста памяти, освобождение JS-колбэков, внешний исходный код Tauri.
