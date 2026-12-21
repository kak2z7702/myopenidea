Применяем третьим в цепочке (после `review-core-fs-create-file-main-thread` и `review-data-http-history-main-thread`): общие `blocking_commands.rs` и `commands.snap`. Один worktree, отдельный коммит на своей ветке. Перед началом проверить, что оба предыдущих закоммичены.

## 1. Тесты, падающие до фикса (src-tauri, crate ide-ssh)

- [x] 1.1 Добавить `ssh_set_secret`, `ssh_password_saved`, `ssh_needs_secret` в `OFF_MAIN_THREAD` в `src-tauri/tests/blocking_commands.rs`. Проверка: `cargo test -p openidea --test blocking_commands`, тест падает и называет все три команды.
- [x] 1.2 Добавить в `crates/ide-ssh/src/manager.rs` тест с `Vault`, запоминающим поток: `secret_async` не ходит в хранилище на потоке воркера рантайма. Нужен тестовый конструктор менеджера с чужим `Vault`. Проверка: `cargo test -p ide-ssh` до фикса не собирается или падает, после проходит. Если конструктор требует больших правок прод-кода, не делать и записать в отчёт.

## 2. Фикс (crates ide-ssh, ide-host)

- [x] 2.1 В `crates/ide-ssh/src/manager.rs` обернуть `saved` в `Arc`, добавить `secret_async` (память, затем `spawn_blocking` для хранилища), перевести на него `session` и `test`. Проверка: `cargo test -p ide-ssh` проходит, включая тест из 1.2.
- [x] 2.2 В `crates/ide-host/src/ops/ssh.rs` перевести `ssh_set_secret`, `ssh_password_saved`, `ssh_needs_secret` на `async` с `tokio::task::spawn_blocking` по образцу `ssh_legacy_passwords`. Типы результатов не менять, `JoinError` обработать на месте (design.md). Проверка: `cargo test -p openidea --test blocking_commands` проходит.
- [x] 2.3 Добавить `.await` в вызов `ssh_set_secret` в `crates/ide-host/tests/integration/ssh_terminal.rs:26`. Проверка: `cargo test -p ide-host --test integration ssh_terminal` проходит, предупреждение «session only» на месте.

## 3. Генерируемые файлы и проверка

- [x] 3.1 Запустить `pnpm gen:bindings`, `commands.snap` и `src/bindings.ts` руками не править. Проверка: `git diff` показывает три строки `ssh_*` с `sync` на `async` в `commands.snap` и ничего в `src/bindings.ts`; если `bindings.ts` изменился, остановиться и сообщить.
- [x] 3.2 Прогнать crates целиком. Проверка: `cargo test -p ide-ssh` и `cargo test -p ide-host` без падений (`rpc.rs:459-475` среди них).
- [x] 3.3 Прогнать тесты src-tauri. Проверка: `cargo test -p openidea` без падений.
- [x] 3.4 Прогнать `cargo fmt --all`, затем один раз `cargo clippy -p ide-ssh -p ide-host -p openidea --all-targets -- -D warnings`. Проверка: без замечаний.
- [x] 3.5 Фронтенд-тесты, которые мокают эти команды. Проверка: `pnpm vitest run src/features/settings src/features/ssh src/features/deployment` проходят.
- [x] 3.6 На macOS с запросом доступа Keychain открыть Settings › SSH Configurations. Проверка: окно IDE отзывчиво, ждёт только страница. Не воспроизводили; без такой машины записать в отчёт «не проверяли». Результат: не проверяли.

Точка остановки: после группы 3 остановиться, показать diff по файлам и открытые вопросы (типы результатов), ждать ответа. Коммит на своей ветке после ответа.

## 4. Завершение

- [x] 4.1 Перед archive убедиться, что в tasks.md нет `[ ]`. Проверка: `grep -n "\[ \]" openspec/changes/review-net-ssh-secret-main-thread/tasks.md`, пусто. Deltas нет (`skip_specs: true`).
