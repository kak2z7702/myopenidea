Задачи заводим по design.md. Применяем первым в цепочке из трёх change'ов с `commands.snap`: после него идут `review-data-http-history-main-thread` и `review-net-ssh-secret-main-thread`. Один worktree, одна ветка и один коммит на change. Не запускать параллельно с ними.

## 1. Тесты, падающие до фикса (src-tauri, crate ide-host)

- [x] 1.1 Добавить `fs_create_file` в `OFF_MAIN_THREAD` в `src-tauri/tests/blocking_commands.rs`. Проверка: `cargo test -p openidea --test blocking_commands`, тест падает с `fs_create_file` в списке команд на главном потоке.
- [x] 1.2 Добавить в `Fake` (`crates/ide-host/tests/integration/vcs_backends.rs`) `files_added` с паузой и записью путей, написать тест «создание файла не держит вызывающий поток, пока VCS отвечает». Проверка: тест падает до фикса (`cargo test -p ide-host --test integration vcs_backends`), после фикса проходит.

## 2. Фикс (crate ide-host)

- [x] 2.1 Сделать `fs_create_file` в `crates/ide-host/src/ops/fs.rs` `async` и выполнить всё тело, включая ветку без проекта и `notify_vcs_of_created_file`, в `host.blocking`. Порядок «файл, BOM, VCS» не менять. Проверка: `cargo test -p openidea --test blocking_commands` проходит.
- [x] 2.2 Добавить `.await` в вызов `fs::fs_create_file` в `crates/ide-host/tests/integration/svn.rs:153`. Проверка: `cargo test -p ide-host --test integration svn` собирается и проходит (тест сам пропускается без svn, так и фиксируем в отчёте).
- [x] 2.3 Прогнать тест из 1.2. Проверка: проходит.

## 3. Генерируемые файлы и проверка

- [x] 3.1 Запустить `pnpm gen:bindings`, не править `commands.snap` и `src/bindings.ts` руками. Проверка: `git diff` показывает одну изменённую строку `fs_create_file ... sync` на `async` в `commands.snap` и ничего в `src/bindings.ts`; иначе остановиться и сообщить.
- [x] 3.2 Прогнать crate целиком, потому что менялась `pub fn` на `pub async fn`. Проверка: `cargo test -p ide-host` без падений.
- [x] 3.3 Прогнать тесты src-tauri. Проверка: `cargo test -p openidea` без падений.
- [x] 3.4 Прогнать `cargo fmt --all`, затем один раз `cargo clippy -p ide-host -p openidea --all-targets -- -D warnings`. Проверка: без замечаний.
- [x] 3.5 Если есть машина с Perforce: New File в дереве проекта при недоступном `P4PORT`. Проверка: окно отзывчиво. Не измеряем; без Perforce — написать в отчёте «не проверяли». Результат: не проверяли (нет машины с Perforce).

Точка остановки: после группы 3 остановиться, показать diff по файлам и ждать ответа. Коммит на своей ветке делаем после ответа пользователя; следующий change цепочки не начинать, пока этот не закоммичен.

## 4. Завершение

- [x] 4.1 Перед archive убедиться, что в tasks.md нет `[ ]`. Проверка: `grep -n "\[ \]" openspec/changes/review-core-fs-create-file-main-thread/tasks.md`, пусто. Deltas нет (`skip_specs: true`), сверять нечего.
