Номера строк указаны по снимку main.

## Как сейчас

1. Settings › SSH Configurations и Deployment зовут `ssh_needs_secret` и `ssh_password_saved`, диалог пароля — `ssh_set_secret`.
2. Все три объявлены обычными `fn` в `crates/ide-host/src/ops/ssh.rs`, в `src-tauri/tests/commands.snap` у них `sync`: Tauri выполняет их на главном потоке.
3. `SshManager::needs_secret`, `password_saved` и `set_secret` (`crates/ide-ssh/src/manager.rs`) идут в `SecretFile::get`, `set` или `delete`. Они берут глобальный `LOCK` процесса (`secrets.rs`) и обращаются к хранилищу ОС: Keychain, Secret Service через D-Bus, Credential Manager.
4. `off_runtime` в `secrets.rs` на потоке без tokio-рантайма (главный поток) просто вызывает замыкание на месте.
5. Здесь проблема: запрос доступа Keychain, разблокировка коллекции Secret Service или таймаут D-Bus держат главный поток, и вся IDE не отвечает. Из-за общего `LOCK` главный поток ждёт и тогда, когда его запрос быстрый, а другой поток уже ждёт хранилище (например, `SshManager::session` при подключении).
6. Побочная проблема: `SshManager::session` и `SshManager::test` зовут `self.secret(...)` прямо на воркере tokio. Внутри `off_runtime` запускает `std::thread::scope` и ждёт `join`, воркер стоит всё это время.

Где именно проблема: три синхронные команды ходят в хранилище паролей ОС на главном потоке, а `session` и `test` делают то же на воркере async-рантайма.

## Решения

### Три команды становятся async, работа с хранилищем идёт в `spawn_blocking`

По образцу `ssh_legacy_passwords` в том же файле: клонируем `host.ssh` (это `Arc`) и выполняем вызов в `tokio::task::spawn_blocking`. `desktop_body = spawn` не берём: он требует отдельного desktop-тела и не переносит работу в нужный пул (блокирующий пул рантайма).

### Типы результата не меняем

`ssh_set_secret` возвращает `()`, `ssh_password_saved` — `bool`, `ssh_needs_secret` уже `IdeResult<bool>`. Правило проекта «каждая команда возвращает `IdeResult<T>`» тут уже нарушено; перевод двух команд на `IdeResult` поменял бы `src/bindings.ts` и вызовы на фронтенде (`staging.ts`, `SshFolderDialog.tsx`, `DeploymentBody.tsx`, `session.ts`, `deployment/ssh.ts` и их тесты). Это вне объёма, поэтому типы остаются, а ошибку `JoinError` обрабатываем на месте:

- `ssh_password_saved`: при панике или отмене задачи пишем `tracing::warn!` и возвращаем `false`.
- `ssh_set_secret`: при паническом завершении задачи шлём то же предупреждение в окно (`IdeEvent::Notify`, `Warning`), что и при ошибке хранилища, с общим текстом без внутренних деталей.
- `ssh_needs_secret`: ошибку `JoinError` отдаём как `IdeError::internal(...)`, как в `ssh_legacy_passwords`.

Существующее предупреждение «Could not save credential» при ошибке сохранения (проверяет `crates/ide-host/tests/integration/ssh_terminal.rs:26`) остаётся без изменений: текст берётся из ошибки `SshManager::set_secret`.

Если при apply окажется, что менять типы всё-таки проще (например, генератор настаивает), остановиться и спросить: затронет `src/bindings.ts` и фронтенд.

### `SshManager::session` и `SshManager::test`

Достаём секрет без блокировки воркера. Поле `saved: SecretFile` оборачиваем в `Arc<SecretFile>` и добавляем приватный `async fn secret_async(&self, config: &SshConfiguration) -> Option<String>`:

1. Сначала смотрим `entered` (мьютекс в памяти, быстро) и `config.save_secret`.
2. Если нужно ходить в хранилище, клонируем `Arc<SecretFile>` и id и вызываем `get` в `spawn_blocking`.

`session` и `test` используют `secret_async`. Синхронный `secret` остаётся для вызывающих из blocking-контекста (`needs_secret`, `password`). Это второй вариант из proposal, но без смены `&self` на `self: &Arc<Self>`, чтобы не трогать всех вызывающих.

Порядок внутри `session` (проверка `live`, замок `opening`, `config`, секрет, `connect`) не меняется. Пункт 2 из `review-net-minor-fixes` правит ту же функцию, поэтому наш change идёт раньше.

### `LOCK` не трогаем

Он защищает read-modify-write индекса. Сужение сложнее переноса вызова с главного потока, и им же пользуются `review-core-settings-get-keychain-main-thread` и `review-agents-mcp-settings-main-thread`. Оформляем отдельным change.

### `commands.snap` и общие файлы

`commands.snap` генерируется (`pnpm gen:bindings`), руками не правим. Три change'а (`review-core-fs-create-file-main-thread`, `review-data-http-history-main-thread`, `review-net-ssh-secret-main-thread`) применяем строго по очереди в одном worktree, каждый отдельным коммитом на своей ветке. Этот идёт третьим. Перед началом проверяем, что два предыдущих закоммичены, а `blocking_commands.rs` и `commands.snap` в дереве чистые.

### Тесты

- `src-tauri/tests/blocking_commands.rs`: `ssh_set_secret`, `ssh_password_saved`, `ssh_needs_secret` в `OFF_MAIN_THREAD`. До фикса падает, после проходит. Пишется первым.
- `crates/ide-host/tests/integration/ssh_terminal.rs:26`: вызывает `ssh_set_secret` синхронно, теперь `.await`; тест должен проходить, предупреждение сохраняется.
- `crates/ide-host/tests/integration/rpc.rs:459-475` проходит без правок.
- Юнит-тест в `crates/ide-ssh/src/manager.rs`: тестовый `Vault`, который записывает идентификатор потока, и проверка, что `secret_async` вызвал его не на потоке воркера рантайма. Для этого нужен конструктор менеджера с чужим `Vault` в `#[cfg(test)]` внутри `manager.rs` (`SecretFile::with_vault` уже есть). Если конструктор потребует заметных правок прод-кода, ограничиться тестом из `blocking_commands.rs` и сказать об этом в отчёте.

## Файлы

- `crates/ide-host/src/ops/ssh.rs`: три команды.
- `crates/ide-ssh/src/manager.rs`: поле `saved`, `secret_async`, `session`, `test`.
- `src-tauri/tests/blocking_commands.rs`, `src-tauri/tests/commands.snap` (генератором).
- `crates/ide-host/tests/integration/ssh_terminal.rs`.
- `crates/ide-ssh/src/secrets.rs` не меняется.

## Не меняется

- Формат файла индекса, ключи в хранилище ОС, `LOCK`, миграция старых паролей (`resolve_legacy_passwords`).
- Имена, аргументы и результаты команд для UI и протокола; `src/bindings.ts` остаётся прежним.
- `SecretFile::get`/`set`/`delete`.

## Deltas

Нет: наблюдаемое поведение не меняется, меняется поток выполнения (`skip_specs: true`).

## Риски

- `Arc<SecretFile>` меняет владение поля, нужен `Send + Sync` у `SecretFile`: `Vault: Send + Sync` уже есть, остальные поля не проверяли, увидим при сборке.
- Два вызова `ssh_set_secret` подряд теперь могут исполниться в пуле не по порядку. Порядок внутри хранилища задаёт `LOCK`, но между вызовами порядок не гарантирован; фронтенд ждёт ответ перед следующим вызовом, не проверяли везде.
- Реальное зависание Keychain и выполнение именно на главном потоке внутри Tauri не проверяли и не воспроизводили.
