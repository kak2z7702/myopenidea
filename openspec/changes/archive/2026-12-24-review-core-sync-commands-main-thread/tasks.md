# Задачи

Сначала прочитайте `design.md` этой папки. Папка `openspec/` лежит в основном дереве `/Users/alex/GolandProjects/myopenidea`, в worktree её нет. Код правим только в worktree. Меняются `crates/ide-host/src/ops/{history,xcode_bsp,db,fs,term}.rs`, `crates/ide-host/src/ops/vcs/commands.rs`, `crates/ide-host/tests/integration/db_consoles.rs`, `src-tauri/tests/blocking_commands.rs` и сгенерированный `src-tauri/tests/commands.snap`. Фронтенд не меняется, `pnpm install` нужен только для `pnpm gen:bindings`. Коммит делаете вы; push, PR и archive — координатор.

Доска — `/Users/alex/GolandProjects/myopenidea/.agents-$(date +%F).md`, писать только через `>>`. Все сборки `ide-host` и `openidea` тяжёлые: ждать, пока `heavy-build` свободен, дописать `lock`, после прогона `unlock`. Вывод тестов до и после складывайте в `agent-log.md` этой папки, он пойдёт в PR.

## 1. Рабочее дерево

- [x] 1.1 Из основного дерева: `git fetch upstream`, затем `git worktree add --no-track -b fix/sync-commands-main-thread .worktrees/sync-commands-main-thread upstream/main`. Проверка: `git -C .worktrees/sync-commands-main-thread branch --show-current` → `fix/sync-commands-main-thread`.
- [x] 1.2 Строка `start` на доску: ветка и файлы. Проверка: `tail -1` доски → ваша строка.
- [x] 1.3 `pnpm install` в worktree. Проверка: код выхода → 0.
- [x] 1.4 Убедиться, что девять команд всё ещё синхронные. Проверка: `grep -wE "^(history_put_label|xcode_bsp_setup|db_console_path|db_consoles|db_consoles_dir|fs_create_dir|fs_scratches_dir|term_available_shells|vcs_detected_git)" src-tauri/tests/commands.snap` → девять строк, все заканчиваются на `sync`. Если какую-то уже перевели, убрать её из объёма и записать в `agent-log.md`.

## 2. Тест, который падает до правки

- [x] 2.1 Добавить девять имён в конец `OFF_MAIN_THREAD` в `src-tauri/tests/blocking_commands.rs`. В комментарий над списком дописать, чего там не было: query consoles, поиск программ в `PATH`, каталоги. Проверка (под lock): `cargo test -p openidea --test blocking_commands` → падает и называет ровно эти девять команд. Вывод сохранить.

## 3. Правка

- [x] 3.1 `history.rs` и `xcode_bsp.rs`: `history_put_label` и `xcode_bsp_setup` через `blocking`. Проверка: `cargo check -p ide-host` (под lock) → без ошибок.
- [x] 3.2 `fs.rs`, `term.rs`, `vcs/commands.rs`: `fs_create_dir`, `fs_scratches_dir`, `term_available_shells`, `vcs_detected_git`. Две последние сохраняют тип результата. Проверка: `cargo check -p ide-host` → без ошибок.
- [x] 3.3 `db.rs`: `create_empty`, `console_dir(data_dir: &Path, ...)`, три команды через `host.blocking`. Проверка: `cargo check -p ide-host` → без ошибок; `grep -n "fs::write" crates/ide-host/src/ops/db.rs` → в функциях консолей вызовов нет.
- [x] 3.4 `db_consoles.rs`: `.await` в двух существующих тестах, ожидания не менять. Проверка: `cargo nextest run -p ide-host --test integration db_consoles` (под lock) → зелёные.
- [x] 3.5 Там же новый тест `consoles_created_at_once_get_their_own_files`: восемь одновременных `db_consoles(create: true)` через `tokio::task::JoinSet` и `Arc<Host>`. Ждём в каталоге ровно `console.sql` и `console_1.sql` … `console_7.sql`. Проверка: та же команда → зелёный десять раз подряд.
- [x] 3.6 В том же файле тест: в `console.sql` записан текст, `db_console_path` и `db_consoles(create: true)` его не меняют. Проверка: та же команда → зелёный.
- [x] 3.7 Просмотреть каждую из девяти команд: снаружи `blocking` нет `std::fs`, `exists`, `find_command`, `create_dir`. Проверка: `git diff -- crates/ide-host/src` → весь ввод-вывод внутри замыканий; `vcs_changelists_save` не тронута.

## 4. Проверки и коммит

- [x] 4.1 `pnpm gen:bindings` (под lock). Проверка: `git diff --stat -- src/bindings.ts src-tauri/tests/commands.snap` → в `commands.snap` девять строк сменили `sync` на `async`, `src/bindings.ts` не изменился. Если изменился, вы поменяли тип результата: вернуться к решению 4 в `design.md`.
- [x] 4.2 Проверка (под lock): `cargo test -p openidea --test blocking_commands` → зелёный. Вывод сохранить.
- [x] 4.3 Проверка: `cargo fmt --all --check` → без вывода.
- [x] 4.4 Под lock, по одной. Проверка: `cargo clippy -p ide-host -p openidea --all-targets -- -D warnings` → без предупреждений; `cargo nextest run -p ide-host` → зелёные; `cargo nextest run -p openidea` → зелёные. Чужой упавший тест повторить отдельно и записать результат.
- [x] 4.5 Сверить `design.md` с тем, что вышло, расхождения записать в `agent-log.md`. Проверка: из основного дерева `openspec validate review-core-sync-commands-main-thread --strict` → valid.
- [x] 4.6 Перед коммитом `git branch --show-current`, затем коммит `fix(host): run nine disk and PATH commands off the main thread`. Проверка: `git show --stat HEAD` → только файлы из начала документа; `git status --short` → пусто.
- [x] 4.7 Строка `done` на доску, lock снят. В отчёте: хэш коммита, diff по файлам, вывод `blocking_commands` до и после, отклонения. Проверка: `tail -1` доски → ваша строка.
