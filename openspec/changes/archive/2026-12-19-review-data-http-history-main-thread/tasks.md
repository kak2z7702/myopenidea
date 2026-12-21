Применяем вторым в цепочке (после `review-core-fs-create-file-main-thread`, перед `review-net-ssh-secret-main-thread`): общие `blocking_commands.rs` и `commands.snap`. Один worktree, отдельный коммит на своей ветке. Перед началом проверить, что предыдущий change закоммичен.

## 1. Тест, падающий до фикса (src-tauri)

- [x] 1.1 Добавить `http_history`, `http_history_get`, `http_history_clear` в `OFF_MAIN_THREAD` в `src-tauri/tests/blocking_commands.rs`. Проверка: `cargo test -p openidea --test blocking_commands`, тест падает и называет все три команды.

## 2. Фикс (crate ide-host)

- [x] 2.1 Перевести три команды в `crates/ide-host/src/ops/http.rs` на `async` с `blocking(...)`, `Arc<History>` брать до перехода в пул, trust и типы не менять. Проверка: `cargo test -p openidea --test blocking_commands` проходит.
- [x] 2.2 Убедиться, что JSON-RPC тесты истории проходят без правок. Проверка: `cargo test -p ide-host --test integration rpc` без падений.

## 3. Генерируемые файлы и проверка

- [x] 3.1 Запустить `pnpm gen:bindings`, `commands.snap` и `src/bindings.ts` руками не править. Проверка: `git diff` показывает три строки `http_history*` с `sync` на `async` и ничего в `src/bindings.ts`; иначе остановиться и сообщить.
- [x] 3.2 Прогнать crate целиком (менялись `pub fn`). Проверка: `cargo test -p ide-host` без падений.
- [x] 3.3 Прогнать тесты src-tauri. Проверка: `cargo test -p openidea` без падений.
- [x] 3.4 Прогнать `cargo fmt --all`, затем один раз `cargo clippy -p ide-host -p openidea --all-targets -- -D warnings`. Проверка: без замечаний.
- [x] 3.5 Фронтенд HTTP-клиента не менялся, но проверить, что вызовы не зависели от синхронности. Проверка: `pnpm vitest run src/features/http-client` проходит.

Точка остановки: после группы 3 остановиться, показать diff по файлам, ждать ответа. Коммит на своей ветке делаем после ответа. Следующий change цепочки не начинать, пока этот не закоммичен.

## 4. Завершение

- [x] 4.1 Перед archive убедиться, что в tasks.md нет `[ ]`. Проверка: `grep -n "\[ \]" openspec/changes/review-data-http-history-main-thread/tasks.md`, пусто. Deltas нет (`skip_specs: true`).
