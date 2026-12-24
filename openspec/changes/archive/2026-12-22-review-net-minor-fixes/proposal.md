# Мелкие исправления в удалённой работе, SSH и VCS по итогам ревью

Тип — пакет мелких исправлений (надёжность, память, диск). Находки статического ревью, severity low. Мы читали код main, ничего не запускали и не измеряли. Каждый пункт можно делать и выносить в issue отдельно.

## Проблема

### 1. Загрузка бинарника сервера сжимает его на async-воркере и оставляет `.part` при ошибке

1. Desktop подключается к хосту, где нет этой сборки `openidea-server`. Если подходящего релизного архива нет (локальная или dogfood-сборка), `remote_dev.rs` идёт в ветку `put_with_progress(&tmp, &tokio::fs::read(&local).await?, …)` (`src-tauri/src/remote_dev.rs:930`).
2. Весь бинарник (десятки и сотни мегабайт, debug-сборка больше) читается в память, затем `Session::put_with_progress` синхронно сжимает его `GzEncoder::write_all` прямо в `async fn` (`crates/ide-ssh/src/session.rs:511-522`), на воркере рантайма Tauri. Прогресс всё это время стоит на «Uploading 0%».
3. Если загрузка упала или соединение оборвалось, функция выходит по `?` и файл `<bin>.<pid>-<nanos>.part` остаётся на хосте. Это касается и ветки с релизным архивом (`remote_dev.rs:928`).
4. Здесь расходится: каждая повторная попытка берёт новое уникальное имя (`remote_dev.rs:911-915`), а чистка после успешной установки (`find … ! -name {build}`, `remote_dev.rs:935-947`) удаляет только другие каталоги сборок, но не `.part` внутри текущего. На нестабильном канале `~/.openidea/server/<version>/<build>/` копит частичные копии бинарника.

Где именно проблема: сжатие идёт на async-воркере, а временный файл не удаляется при ошибке.

### 2. Смена SSH-конфигурации оставляет проброс портов старой сессии

1. Удалённое окно (`Connection.session`, `src-tauri/src/remote_dev.rs:118`) или туннель к базе (`crates/ide-ssh/src/tunnel.rs:16`) держит общий `Arc<Session>` конфигурации X. В `~/.ssh/config` для хоста есть `LocalForward 5432`, сессия слушает порт 5432.
2. Пользователь меняет у X хост, пользователя или ключ в Settings. `SshManager::set_configs` (`crates/ide-ssh/src/manager.rs:72-91`) только убирает сессию из карты. Комментарий к функции говорит «sessions of changed or removed ones are closed», но сессия не закрывается: другие владельцы держат её живой вместе со слушателями.
3. Слушатели `LocalForward` останавливаются только в `Drop for Session` (`crates/ide-ssh/src/session.rs:193-199`).
4. Следующий `session(X)` подключается с новыми настройками и зовёт `start_forwards`. Привязка к 5432 падает с «address in use», и это только предупреждение в логе (`session.rs:329-330`).
5. Здесь расходится: локальный 5432 продолжает ходить через старое соединение, на старый хост, со старыми учётными данными, а пользователь думает, что действует новая конфигурация. В UI этого не видно. Воспроизведение в работающем приложении не делали.

Где именно проблема: `set_configs` не останавливает слушателей старой сессии.

### 3. Лог постоянного демона растёт без ротации

1. `connect_or_spawn` открывает `~/.openidea/logs/server-<key>.log` в режиме добавления и отдаёт его демону как stderr (`crates/ide-host/src/daemon.rs:105-110,253-269`).
2. Демон живёт, пока на хосте есть работа (терминалы, агенты, несохранённые правки), а после выхода по простою перезапускается с тем же файлом лога при следующем attach.
3. Никто не обрезает и не ротирует файл. Уровень по умолчанию `info`, `OPENIDEA_LOG` его поднимает (`crates/ide-host/src/bin/server.rs:275-280`).
4. Здесь расходится: на долгоживущем удалённом хосте файл растёт бесконечно. С `OPENIDEA_LOG=debug`, который включают для диагностики и забывают, растёт быстро и может забить диск маленького контейнера.

Где именно проблема: у `server-<key>.log` нет ограничения размера. Ротацию в других местах ревьюер искал грепом по `crates/` и `src-tauri/` (`server-*.log`, `join("logs")`) и не нашёл.

### 4. Сервер игнорирует `$/cancelRequest`, и брошенные запросы продолжают работать

1. Desktop запрашивает у медленного хоста `agent_entries`. Через 30 секунд таймаут в `invoke_reply` бросает future (`src-tauri/src/remote_dev.rs:2141-2148`), и клиент JSON-RPC шлёт `$/cancelRequest` (`crates/ide-jsonrpc/src/lib.rs:886-893`).
2. `ServerHandler::on_notification` ничего не делает (`crates/ide-host/src/rpc.rs:589`).
3. Обработчик продолжает занимать поток блокирующего пула (`spawn_blocking` в `handle_request`, `crates/ide-jsonrpc/src/lib.rs:910-920`) до конца, и результат выбрасывается.
4. Пользователь жмёт Try Again, стартует второй такой же запрос, пока первый ещё идёт.
5. Здесь расходится: повторы накапливают одинаковую дорогую работу на и так медленном хосте. Отменить можно только команды с явным `RequestId`. Насколько часто это бывает на практике, не подтверждали: не трассировали, какие ещё вызывающие бросают удалённые запросы до ответа.

Где именно проблема: сервер не связывает `$/cancelRequest` с выполняемым запросом.

## Что меняем

1. Сжимаем бинарник в `spawn_blocking` или стримим через gzip-энкодер поверх файла. При ошибке делаем `rm -f <tmp>` (по возможности), а чистка после установки удаляет старые `*.part` в каталоге сборки.
2. При смене настроек подключения в `set_configs` явно останавливаем слушателей и удалённые пробросы старой сессии (например, `Session::stop_forwards`) до того, как убрать её из карты.
3. Перед запуском демона ротируем лог, если он больше N МБ (храним один `.1`), или ставим appender с ограничением размера в `init_tracing` для режима демона.
4. В `ServerHandler` держим карту «id JSON-RPC запроса → `CancellationToken`», срабатываем по `$/cancelRequest` и передаём токен командам, которые умеют отменяться.

## Не меняется

- Протокол `openidea-server` для пунктов 1–3. Для пункта 4 меняется только обработка уже отправляемого клиентом `$/cancelRequest`.
- Пути и имена: каталог установки сервера, имя файла лога, формат строк статуса.
- Поведение `ssh` для `LocalForward`: порт, который занят чужим процессом, по-прежнему пропускается с предупреждением.

## Критерий проверки

1. Оборвать SSH-соединение посреди загрузки бинарника и посмотреть каталог сборки на хосте: до фикса там остаётся `.part`, после — нет. Не запускали.
2. Unit-тест с тестовым SSH-сервером: сессия с `LocalForward`, `set_configs` с другим хостом, новая сессия — новый слушатель владеет портом.
3. Запустить демон, раздуть лог выше лимита, переподключиться и проверить, что файл ротирован.
4. Интеграционный тест в `crates/ide-host/tests/integration/rpc.rs`: медленная тестовая команда, клиент бросает запрос, токен на сервере отменён.

## Открытые вопросы

- 06-10 (LAST_ROWS, STATUS_FAILURES) вынесен в review-x-minor-fixes, пункт 12-6.
- Пункт 3: какой лимит и сколько файлов хранить? Предлагаем 10 МБ и один `.1`.
- Пункт 4: стоит ли вообще браться, пока не видели, как часто удалённые запросы бросают до ответа? Предлагаем сначала проверить, кроме `agent_entries`/`agent_providers`, кто ещё так делает.

## Текст для GitHub issue

Каждый блок ниже — отдельный issue.

### Issue 1

Title: Server binary upload compresses on an async worker and leaves `.part` files on failure

**Summary**

When no matching release archive exists, installing `openidea-server` on a remote host reads the whole binary into memory and gzip-compresses it synchronously inside an `async fn`, blocking a runtime worker before the first byte is sent. If the upload fails, the uniquely named `.part` file is left on the host, and post-install cleanup never removes it. Found by static review; not run.

**Mechanism**

1. `src-tauri/src/remote_dev.rs:930` calls `session.put_with_progress(&tmp, &tokio::fs::read(&local).await?, …)`.
2. `Session::put_with_progress` (`crates/ide-ssh/src/session.rs:511-522`) runs `GzEncoder::write_all` over the whole binary on the async worker; progress stays at 0% meanwhile.
3. On error, `?` returns and `<bin>.<pid>-<nanos>.part` (`remote_dev.rs:911-915`) stays on the host (also for the release-archive branch at `:928`).
4. The cleanup after a successful install (`remote_dev.rs:935-947`) only removes other build directories, not `.part` files in the current one.

**Expected vs actual**

- Expected: compression doesn't block a runtime worker; failed attempts leave nothing behind.
- Actual (by code reading): a worker is blocked for the compression; repeated failures accumulate partial binaries in `~/.openidea/server/<version>/<build>/`.

**Proposed fix**

Compress in `spawn_blocking` (or stream through a gzip encoder over the file reader); on error run `rm -f <tmp>` best effort; make the post-install cleanup remove stale `*.part` files in the build directory.

**How to verify**

Kill the SSH connection mid-upload and list the build directory on the host: before the fix a `.part` file remains. Not run.

### Issue 2

Title: Changing an SSH configuration keeps the old session's LocalForward listeners bound

**Summary**

`SshManager::set_configs` only removes a changed configuration's session from its map; its doc comment says such sessions are closed, but other holders (a remote window, a DB tunnel) keep the old `Arc<Session>` alive together with its `LocalForward` listeners. The new session then fails to bind the same port and only logs a warning, so the local port keeps forwarding through the old host and credentials. Found by static review; not reproduced in the app.

**Mechanism**

1. A remote window (`src-tauri/src/remote_dev.rs:118`) or tunnel (`crates/ide-ssh/src/tunnel.rs:16`) holds the shared session of configuration X with `LocalForward 5432`.
2. The user changes host / user / key of X; `set_configs` (`crates/ide-ssh/src/manager.rs:72-91`) removes the map entry only.
3. Listeners are aborted only in `Drop for Session` (`crates/ide-ssh/src/session.rs:193-199`).
4. The next `session(X)` calls `start_forwards`; binding 5432 fails with "address in use" and is logged as a warning (`session.rs:329-330`).

**Expected vs actual**

- Expected: after editing the configuration, forwarded ports go through the new connection.
- Actual (by code reading): they keep going through the old connection to the old host; nothing in the UI shows it.

**Proposed fix**

When a configuration's connection settings change, stop the old session's listeners and remote forwards (e.g. an explicit `Session::stop_forwards`) before dropping it from the map, or close the session and let holders reconnect.

**How to verify**

Unit test with the test SSH server: create a session with a `LocalForward`, call `set_configs` with a changed host, open a new session, assert the new session's listener owns the port.

### Issue 3

Title: Persistent daemon log `server-<key>.log` grows without rotation

**Summary**

The daemon's stderr goes to `~/.openidea/logs/server-<key>.log`, opened in append mode on every spawn, and nothing truncates or rotates it. On a long-lived remote host it grows forever; with `OPENIDEA_LOG=debug` left on it can fill a small container disk. Found by static review; rotation elsewhere was searched for in `crates/` and `src-tauri/` (`server-*.log`, `join("logs")`) and not found.

**Mechanism**

1. `connect_or_spawn` opens the log with `append(true)` and passes it as the daemon's stderr (`crates/ide-host/src/daemon.rs:105-110,253-269`).
2. The daemon lives while the host has work and is respawned with the same file after an idle exit.
3. Default level is `info`, overridable by `OPENIDEA_LOG` (`crates/ide-host/src/bin/server.rs:275-280`).

**Expected vs actual**

- Expected: bounded log size.
- Actual (by code reading): unbounded growth.

**Proposed fix**

Before spawning, rotate when the file exceeds N MB (keep one `.1`), or use a size-limited appender in `init_tracing` for daemon mode.

**How to verify**

Start a daemon, push its log past the limit, reattach, check that the file was rotated.

### Issue 4

Title: openidea-server ignores `$/cancelRequest`, so abandoned remote requests keep running

**Summary**

When the desktop drops a remote request (e.g. the 30 s timeout on `agent_entries` / `agent_providers`), the JSON-RPC client sends `$/cancelRequest`, but the server's `on_notification` is empty. The handler keeps a blocking-pool thread until it finishes and its result is discarded; a retry starts identical work in parallel. Only commands with an explicit `RequestId` can be cancelled. Suspected impact, not reproduced: we did not trace which other callers drop remote requests before they complete.

**Mechanism**

1. `invoke_reply` times out `agent_entries` / `agent_providers` after 30 s and drops the future (`src-tauri/src/remote_dev.rs:2141-2148`).
2. `PendingGuard::drop` sends `$/cancelRequest` (`crates/ide-jsonrpc/src/lib.rs:886-893`).
3. `ServerHandler::on_notification` is a no-op (`crates/ide-host/src/rpc.rs:589`).
4. The request keeps running on the blocking pool (`handle_request`, `crates/ide-jsonrpc/src/lib.rs:910-920`).

**Expected vs actual**

- Expected: a cancelled request stops (or at least its cancellable work does).
- Actual (by code reading): it runs to completion; retries pile up on a slow host.

**Proposed fix**

Keep a map from JSON-RPC request id to a `CancellationToken` in `ServerHandler`, fire it on `$/cancelRequest`, and pass it to commands that accept cancellation.

**How to verify**

Integration test in `crates/ide-host/tests/integration/rpc.rs`: a slow test command, the client drops the request, assert the server-side token is cancelled.

## Решение

- Решение: берём с поправкой, но пакет разбиваем на четыре самостоятельных change (у проблем разная критичность, объединённый PR нарушает правило «одна проблема на PR»). При apply разбить на отдельные PR по пунктам.
- Приоритет: P2 для пакета (по пунктам ниже), сложность L
- Что поправить в proposal перед apply: см. пункты.
  1. Загрузка серверного бинарника: берём с поправкой, P2, S. Сжатие вынести в `spawn_blocking`. Удалять свой временный файл и только заведомо устаревшие `.part`, иначе сорвём параллельную установку из другого окна. После разрыва SSH немедленная очистка не гарантируется.
  2. Старые SSH-пробросы: берём с поправкой, P0, M. Останавливать только конфигурационные пробросы, динамические `RemoteForward` сохранять. Синхронизировать остановку с уже идущим подключением и дождаться освобождения порта. Риск высокий.
  3. Лог демона: берём с поправкой, P2, S/M. Ротация перед запуском не ограничивает работающий демон, а повторный attach возвращает существующее соединение до открытия лога, поэтому делаем ротацию во время работы.
  4. Игнорирование `$/cancelRequest`: берём с поправкой, P2, M/L. `agent_entries` и `agent_providers` не принимают токен, `on_request` не получает RPC ID, одной картой токенов не обойтись. Нужны регистрация токена до запуска обработчика, защита от гонки с отменой и кооперативная отмена конкретных операций. Риск высокий.
  - Пункт 06-10, вынесенный в `review-x-minor-fixes`, Codex отдельно не проверял.
- Порядок и зависимости:
  - Пункт 2 после `review-net-ssh-secret-main-thread`: оба правят `SshManager::session` в `manager.rs`, одновременно эту функцию не трогать.
  - Пункты 1 и 2 вместе с `review-net-ssh-dead-link-detection` пересекаются по `session.rs` и `remote_dev.rs`, функции в основном разные. Параллельная разработка допустима, слияние по очереди, heartbeat последним.
  - Пункт 4 после `review-net-ws-unbounded-queue` (общие `rpc.rs`, жизненный цикл `ServerHandler` и peer), до heartbeat. Согласовать с `review-lsp-hung-server-unbounded-queue` и `review-lsp-minor-fixes` (общий `ide-jsonrpc`), глобально поведение `Peer::connect` не менять.
  - Пункт 3 можно параллельно с остальными; `daemon.rs` также правит `review-editor-minor-fixes`, функции разные.
  - Пункт 1 желательно согласовать с `review-core-remote-channel-leak` (`remote_dev.rs`).
- Не проверено: скорость роста лога демона и заполнение диска; частота накопления запросов без отмены; содержимое пункта, вынесенного в `review-x-minor-fixes`.

## Итог

Дата: 2026-12-22. Код сверяли с upstream/main 87f5a2882, ничего не запускали.

Вердикт: пункты 1–3 исправлены, пункт 4 не стоит делать.

- Пункт 1 (загрузка бинарника сервера): исправлено, PR #11574, коммит 1367bbd0e.
- Пункт 2 (пробросы старой SSH-сессии): исправлено, PR #11505, коммит 761ce0b52.
- Пункт 3 (лог демона): исправлено, PR #11583, коммит 08cd76e6a.
- Пункт 4 (`$/cancelRequest`): код прежний, `on_notification` пустой (`crates/ide-host/src/rpc.rs:728`). Не стоит делать. По таймауту запрос бросают только пять команд в `invoke_reply` (`src-tauri/src/remote_dev.rs:2740-2757`), других мест не искали. `agent_entries` и `agent_providers` токена отмены не принимают, так что без переделки самих команд отменять нечего. Объём M/L и высокий риск ради нескольких лишних повторов.
