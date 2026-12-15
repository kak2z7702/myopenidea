# Не ходить в системное хранилище паролей из главного потока

Тип — исправление (зависание интерфейса). Находка статического ревью, severity high. Мы читали код main, ничего не запускали и зависание не воспроизводили.

## Проблема

1. Пользователь открывает Settings › SSH Configurations или настройки Deployment. UI вызывает `ssh_needs_secret` (`src/features/settings/pages/SshBody.tsx:221`) или `ssh_password_saved` (`src/features/settings/pages/DeploymentBody.tsx:307`). После диалога пароля UI вызывает `ssh_set_secret` (`src/features/ssh/session.ts:89`).
2. Все три команды объявлены обычными `fn`, без `async` (`crates/ide-host/src/ops/ssh.rs:19-27,40-43,46-49`). Макрос `#[command]` для такой функции выбирает режим `sync` (`crates/ide-command/src/lib.rs:198-206`), и Tauri-адаптер получается обычной `#[tauri::command] pub fn` (`src-tauri/src/commands/mod.rs:94-107`). Tauri 2 выполняет синхронные команды на главном потоке, том самом, который крутит webview и события окна.
3. `SshManager::needs_secret`, `password_saved` и `set_secret` (`crates/ide-ssh/src/manager.rs:109-127,141-152,236-238`) идут в `SecretFile::get`, `set` или `delete`.
4. `SecretFile` оборачивает работу в `off_runtime` (`crates/ide-ssh/src/secrets.rs:124-132`). На главном потоке tokio-рантайма нет, поэтому замыкание выполняется прямо здесь, на главном потоке.
5. Замыкание берёт глобальный `LOCK` на весь процесс (`secrets.rs:23`), читает и иногда переписывает индекс и обращается к хранилищу ОС: Keychain на macOS, Secret Service через D-Bus на Linux, Credential Manager на Windows (`secrets.rs:152-193`).
6. Здесь расходится с правилом репозитория «долгая работа не блокирует UI-поток». Хранилище может ждать сколько угодно: окно Keychain с запросом доступа (например, после обновления приложения сменилась подпись), запрос разблокировки коллекции Secret Service, таймаут D-Bus. Всё это время главный поток стоит, и вся IDE не отвечает.
7. Из-за общего `LOCK` главный поток ждёт и тогда, когда его собственный запрос быстрый: достаточно, чтобы другой поток уже ждал ответа хранилища. Например, `SshManager::session` при подключении зовёт `self.secret(&config)` (`manager.rs:165`).

Отдельная, меньшая проблема: из async-кода `off_runtime` запускает поток через `std::thread::scope` и ждёт его `join`. Воркер tokio в `SshManager::session` стоит всё это время.

Где именно проблема: синхронные команды `ssh_set_secret`, `ssh_password_saved`, `ssh_needs_secret` выполняют обращение к хранилищу паролей ОС на главном потоке.

## Что меняем

- Делаем три команды `async` и выполняем работу с хранилищем в `tokio::task::spawn_blocking`, как уже сделано в `ssh_legacy_passwords` (`ssh.rs:31-36`). Другой вариант: оставить тело синхронным и пометить `desktop_body = spawn`. Выберем при реализации.
- В `SshManager::session` достаём секрет через `spawn_blocking`, а не через `off_runtime` на воркере.
- По желанию сужаем `LOCK`: держим его на чтение и запись индекса, но не на время запроса к хранилищу ОС. Это решаем отдельно, см. вопросы.

## Не меняется

- Формат файла индекса и ключи в хранилище ОС.
- Поведение команд для UI и протокола: те же имена, аргументы и результаты. При смене `fn` на `async fn` сигнатура в `src/bindings.ts` должна остаться той же; если поменяется, перегенерируем.
- Миграция старых паролей (`resolve_legacy_passwords`).

## Критерий проверки

- Тест в `ide-host` (или ручная проверка): `Vault`-заглушка, которая блокируется на `get`, и проверка, что вызов команды не держит вызывающий поток. Как именно сделать такой тест для Tauri-адаптера, ещё не решили.
- Ручная проверка на macOS: настроить ACL элемента Keychain так, чтобы был запрос доступа, открыть Settings › SSH Configurations. До фикса окно IDE не отвечает, пока висит запрос; после фикса ждёт только эта страница. Не воспроизводили.
- `crates/ide-host/tests/integration/rpc.rs:459-475` и `ssh_terminal.rs:26` продолжают проходить.

## Открытые вопросы

- Насколько часто на практике появляется запрос Keychain или Secret Service — не проверяли.
- Сужать ли `LOCK`: он защищает read-modify-write индекса, и разнести его аккуратно сложнее, чем перенести вызов с главного потока. Предлагаем сначала только перенос.
- Есть ли другие синхронные команды, которые ходят в `SecretFile` (например, у FTP или баз данных), — не проверяли.

## Текст для GitHub issue

Title: SSH secret commands block the Tauri main thread on OS keychain access

**Summary**

`ssh_set_secret`, `ssh_password_saved` and `ssh_needs_secret` are synchronous commands. Tauri 2 runs synchronous commands on the main thread, and these three end up calling the OS credential store (Keychain / Secret Service / Credential Manager) inline. If the store waits on a user prompt or a D-Bus timeout, the whole IDE window stops responding. Found by static review; not reproduced.

**Mechanism**

1. The UI calls `ssh_needs_secret` (`src/features/settings/pages/SshBody.tsx:221`), `ssh_password_saved` (`src/features/settings/pages/DeploymentBody.tsx:307`) or `ssh_set_secret` (`src/features/ssh/session.ts:89`).
2. The commands are plain `fn` (`crates/ide-host/src/ops/ssh.rs:19-27,40-43,46-49`), so `#[command]` picks `run: sync` (`crates/ide-command/src/lib.rs:198-206`) and the derived adapter is a plain `#[tauri::command] pub fn` (`src-tauri/src/commands/mod.rs:94-107`), which Tauri runs on the main thread.
3. `SshManager::set_secret` / `password_saved` / `needs_secret` (`crates/ide-ssh/src/manager.rs:109-127,141-152,236-238`) call `SecretFile::get` / `set` / `delete`.
4. `off_runtime` (`crates/ide-ssh/src/secrets.rs:124-132`) runs the closure inline because the main thread has no tokio runtime.
5. The closure takes the process-wide `LOCK` (`secrets.rs:23`) and calls the OS credential store (`secrets.rs:152-193`).
6. Because of the shared `LOCK`, the main thread also waits whenever another thread is already blocked on the store, e.g. `SshManager::session` fetching a secret while connecting (`manager.rs:165`). That call also blocks a tokio worker through `off_runtime`'s scoped thread + `join`.

**Expected vs actual**

- Expected: a slow or prompting credential store delays only the settings page or the connection that needs the secret.
- Actual (by code reading): the main thread is blocked for as long as the store takes, so the whole window beachballs. This contradicts the repo rule "Long work never blocks the UI thread".

**Proposed fix**

- Make the three commands `async` and run the store access in `spawn_blocking` (like `ssh_legacy_passwords` in the same file), or mark them `desktop_body = spawn`.
- In `SshManager::session`, fetch the secret with `spawn_blocking` instead of blocking a worker.
- Optionally narrow `LOCK` so a pending OS prompt for one key doesn't block index reads for others (separate step).

**How to verify**

- On macOS, change the Keychain item's ACL so access prompts, then open Settings > SSH Configurations: before the fix the whole window stops responding while the prompt is open; after, only that page waits. Not reproduced yet.
- Existing tests: `crates/ide-host/tests/integration/rpc.rs` (ssh commands), `ssh_terminal.rs`.
- Not measured.

## Решение

- Решение: берём с поправкой
- Приоритет: P0, сложность S
- Что поправить в proposal перед apply:
  - Делать `async` + `spawn_blocking` по образцу `ssh_legacy_passwords`. Исправить также `SshManager::test` (`manager.rs:201`).
  - `desktop_body = spawn` требует отдельного desktop-тела и сам по себе не переносит блокирующую работу в нужный пул. `LOCK` в `secrets.rs` пока не трогаем.
  - Две команды возвращают `()` и `bool`; по правилу `IdeResult` смена типов затронет `src/bindings.ts` (регенерировать, не править) и UI.
  - `ssh_terminal.rs:26` вызывает функцию синхронно, тест адаптировать. Сохранить существующее предупреждение при ошибке сохранения. Риск средний.
- Порядок и зависимости: в первой очереди, до пункта 2 `review-net-minor-fixes` (общая функция `SshManager::session` в `manager.rs`). Согласовать стратегию переноса блокирующих вызовов с `review-core-settings-get-keychain-main-thread` и `review-agents-mcp-settings-main-thread` (общие `SecretFile` и `LOCK`); изменение самого `LOCK` оформить отдельным change. Общий тест главного потока и `commands.snap` согласовать с `review-core-sync-commands-main-thread`.
- Не проверено: выполнение именно на главном потоке внутри внешнего Tauri и фактическое зависание окна (обращение к Vault происходит не при каждом открытии настроек).
