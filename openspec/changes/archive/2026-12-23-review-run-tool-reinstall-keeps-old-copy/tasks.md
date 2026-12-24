# Задачи

Crate: `ide-tools`, одна строка в `ide-host`. Перед началом прочитать `proposal.md` (раздел «Сверка»), `design.md` и `specs/tool-installation/spec.md`. Где proposal расходится с design, верен design.

Правила для всех задач:

- Работаем только в worktree из задачи 1.1. Код в основном дереве не трогаем.
- Любой `cargo build`, `clippy`, `nextest` запускаем под блокировкой на доске `/Users/alex/GolandProjects/myopenidea/.agents-2026-12-22.md` (после полуночи — файл с новой датой). Прочитать доску: если последний `lock` на `heavy-build` не снят, ждать. Потом дописать через `>>` строку `HH:MM | tool-reinstall-apply | lock | heavy-build (что запускаю)`, после прогона — такую же с `unlock`. `cargo fmt` блокировки не требует.
- `CARGO_TARGET_DIR` не выставлять: у worktree своя папка сборки.
- Комментарии в коде на английском, короткие, про причину. Историю правок в них не писать.
- Не коммитить без просьбы координатора, не пушить, PR не открывать.

## 1. Подготовка

- [x] 1.1 Создать worktree: `git fetch upstream && git worktree add --no-track -b fix/tool-reinstall-keeps-old-copy .worktrees/tool-reinstall-keeps-old-copy upstream/main` из `/Users/alex/GolandProjects/myopenidea`. `pnpm install` не нужен, фронтенд не меняется. Проверка: `git -C .worktrees/tool-reinstall-keeps-old-copy branch --show-current` → `fix/tool-reinstall-keeps-old-copy`; `git -C .worktrees/tool-reinstall-keeps-old-copy status --short` → пусто.
- [x] 1.2 Записать на доску строку `start` с веткой и файлами `crates/ide-tools/src/{lib,replace,tests}.rs`, `crates/ide-host/src/lib.rs`. Проверка: `tail -3 .agents-2026-12-22.md` → строка есть.
- [x] 1.3 Убедиться, что проблема на месте: `grep -n "remove_dir_all(&dir)\|remove_dir_all(&bin)" crates/ide-tools/src/lib.rs`. Проверка: совпадения есть внутри `install_go`, `install_gem`, `install_dotnet_tool`, `install_venv`, `install_pip_target`. Если нет, остановиться и сообщить координатору.

## 2. Тесты, которые падают до правки

Все в `crates/ide-tools/src/tests.rs`, с `#[cfg(unix)]`, на обвязке `Env` и `env.script`. Прежнюю копию создаёт общий помощник `installed(env, name, exe_rel)`: исполняемый скрипт `echo old` по пути `<root>/<name>/<exe_rel>` и манифест `{"version":"1.0.0-old","source":"x"}`. Проверку делает помощник `assert_old_copy_works(env, name, exe_rel)`: файл запускается и печатает `old`, манифест прежний, `.previous-<name>` нет, `tools.info(name)` даёт `Installed` и версию `1.0.0-old`.

Установки одного имени в одном процессе присоединяются друг к другу. Поэтому тесты на `csharp-ls` берут готовый `CSHARP_LS_INSTALL`, на `debugpy` — `DEBUGPY_INSTALL`, для `gopls` и `solargraph` завести такие же статики и взять их и в уже существующих `go_installers_use_selected_sdk_instead_of_broken_mise_shim` и `gem_install_wraps_stubs_with_gem_home`.

- [x] 2.1 `a_failed_go_reinstall_keeps_the_old_copy`: `gopls`, `bin/gopls`, фальшивый `go` с `exit 1`. Проверка: `cargo nextest run -p ide-tools a_failed_go_reinstall` → падает, старого файла нет.
- [x] 2.2 `a_failed_gem_reinstall_keeps_the_old_copy`: `solargraph`, `bin/solargraph`, скрипты `gem` и `ruby`, `gem` с `exit 1`. Проверка: `cargo nextest run -p ide-tools a_failed_gem_reinstall` → падает.
- [x] 2.3 `a_failed_dotnet_reinstall_keeps_the_old_copy`: `csharp-ls`, `bin/csharp-ls`. Два случая: `dotnet tool install` возвращает ошибку (обвязка `dotnet_with_nuget`, вместо `FAKE_TOOL_INSTALL` — `exit 1`) и слишком старый SDK, как в `dotnet_tool_too_new_for_every_sdk_names_the_sdk_it_needs`. Проверка: `cargo nextest run -p ide-tools a_failed_dotnet_reinstall` → падает.
- [x] 2.4 `a_failed_venv_reinstall_keeps_the_old_copy`: `ty`, `venv/bin/ty`, фальшивый `uv`: `venv` создаёт папку, `pip` возвращает 1. Проверка: `cargo nextest run -p ide-tools a_failed_venv_reinstall` → падает.
- [x] 2.5 `a_failed_pip_target_reinstall_keeps_the_old_copy`: `debugpy`, вместо исполняемого файла — `lib/debugpy/__init__.py` с текстом `old`, `python3` отвечает 0 на `-m pip --version` и 1 на `install`. Проверка: `cargo nextest run -p ide-tools a_failed_pip_target_reinstall` → падает.
- [x] 2.6 `a_cancelled_reinstall_keeps_the_old_copy`: `gopls`, фальшивый `go` создаёт файл-метку и делает `exec /bin/sleep 30`. Второй поток ждёт метку (не дольше 10 секунд) и отменяет токен. Ждём `ErrorKind::Cancelled` и старую копию. Проверка: `cargo nextest run -p ide-tools a_cancelled_reinstall` → падает.
- [x] 2.7 Охранный `a_failed_first_install_leaves_nothing_behind`: `gopls` без прежней копии, `go` с `exit 1`; папки `gopls` и `.previous-gopls` нет. Проверка: `cargo nextest run -p ide-tools a_failed_first_install` → проходит и до правки, и после.
- [x] 2.8 Сохранить вывод падений для PR. Проверка: `cargo nextest run -p ide-tools --no-fail-fast -E 'test(reinstall_keeps_the_old_copy)' > /tmp/tool-reinstall-before.txt 2>&1`; `grep -c FAIL /tmp/tool-reinstall-before.txt` → не меньше 6.

Точка остановки: все шесть падают именно потому, что старой копии нет, а не из-за ошибки в обвязке.

## 3. Замена с возвратом (`ide-tools`)

- [x] 3.1 Вынести из `put_in_place` переименование прежней папки в `move_aside(dest, aside, cancel)`, поведение и текст ошибки не менять. Проверка: `cargo nextest run -p ide-tools -E 'test(a_cancelled_install_leaves) | test(moving_a_locked)'` → проходят.
- [x] 3.2 Создать `crates/ide-tools/src/replace.rs` по решениям 2, 3, 5 и 6 из design: `Replacement`, `recover`, `discard`, `lock_tool`. Константу `MANIFEST` брать из `lib.rs`. Проверка: `cargo check -p ide-tools --tests` → собирается (предупреждения о неиспользуемом коде до 3.4 допустимы).
- [x] 3.3 Тесты в `replace.rs`, без скриптов и без `cfg(unix)`, чтобы шли и на Windows: возврат после ошибки; первая установка; отменённый токен в `begin` ничего не меняет; `Drop` без `commit` возвращает копию; `commit` оставляет новую и убирает `.previous-`; четыре строки таблицы `recover`; `rollback`, если в новой папке уже есть манифест. Проверка: `cargo nextest run -p ide-tools replace::` → все проходят.
- [x] 3.4 Встроить в `install_for_runtime` по решению 4. Убрать `remove_dir_all` из пяти установщиков. Проверка: `cargo nextest run -p ide-tools -E 'test(reinstall_keeps_the_old_copy) | test(a_failed_first_install)'` → все проходят; `awk '/fn install_go\(/,/fn gem_bin_dirs/' crates/ide-tools/src/lib.rs | grep -c remove_dir_all` → 0, так же глазами в остальных четырёх.
- [x] 3.5 Перевести удаление прежней копии в `unpack_release` на `discard`. Проверка: `cargo nextest run -p ide-tools -E 'test(release_install) | test(downloaded)'` → проходят.
- [x] 3.6 `uninstall_for_runtime`: блокировка и уборка `.previous-<имя>` по решению 8. Тест `uninstalling_removes_an_interrupted_previous_copy`: после удаления `recover_interrupted_installs` ничего не возвращает. Проверка: `cargo nextest run -p ide-tools uninstalling_removes` → проходит.
- [x] 3.7 Тест `another_process_installing_the_tool_is_left_alone`: взять `lock_tool` на `gopls` в самом тесте (второй открытый файл ведёт себя как другой процесс). `install` и `uninstall` возвращают `AlreadyExists`, папка не изменилась; `recover_interrupted_installs` при живой блокировке не трогает `.previous-gopls`, после её снятия возвращает копию. Проверка: `cargo nextest run -p ide-tools another_process_installing` → проходит.

## 4. Восстановление при запуске

- [x] 4.1 `recover_interrupted_installs` по решению 7, экспорт из `lib.rs` рядом с `drop_moved_venvs`. Тесты: нет каталога — не паникует; неизвестное имя не трогает; `.removing-*` удаляет (ждать до 10 секунд, удаление фоновое). Проверка: `cargo nextest run -p ide-tools recover_interrupted` → проходят.
- [x] 4.2 Вызов в `Host::new` (`crates/ide-host/src/lib.rs`) после `SettingsStore::load`. Тест рядом с тестами `Host`: в `local_data_dir` лежит `tools/.previous-gopls` с манифестом, папки `tools/gopls` нет, после `Host::new(HostConfig::for_test(...))` папка вернулась. Путь брать из поля `local_data_dir` тестового конфига. Проверка: `cargo nextest run -p ide-host interrupted_tool_install` → падает без вызова, проходит с ним.

## 5. Итоговые проверки

- [x] 5.1 Формат. Проверка: `cargo fmt --all --check` → без вывода.
- [x] 5.2 Линт, один раз. Проверка: `cargo clippy -p ide-tools -p ide-host --all-targets -- -D warnings` → без предупреждений.
- [x] 5.3 Весь `ide-tools`. Проверка: `cargo nextest run -p ide-tools` → все проходят. Отдельно `cargo test -p ide-tools --lib` → проходит: там тесты идут в одном процессе, и видны забытые общие слоты.
- [x] 5.4 Весь `ide-host`. Проверка: `cargo nextest run -p ide-host --no-fail-fast` → новых падений нет. Тесты `distribution::*mirror*` раньше падали и на upstream из-за HTTP 404; каждое падение повторить на чистом `upstream/main` и записать результат.
- [x] 5.5 Вывод после правки для PR. Проверка: `cargo nextest run -p ide-tools --no-fail-fast -E 'test(reinstall_keeps_the_old_copy)' > /tmp/tool-reinstall-after.txt 2>&1` → все проходят.
- [x] 5.6 Типы IPC не менялись. Проверка: `git diff --stat upstream/main -- src src/bindings.ts wit` → пусто. `gen:bindings` и проверка в приложении не нужны: видимых изменений интерфейса нет, доказательство — тесты до и после.
- [x] 5.7 Сверить `specs/tool-installation/spec.md` с тестами: у каждого сценария есть тест. Проверка: `openspec validate review-run-tool-reinstall-keeps-old-copy --strict` → valid.
- [x] 5.8 Снять блокировку, записать `done` на доску, отдать координатору список файлов и пути к `/tmp/tool-reinstall-before.txt` и `/tmp/tool-reinstall-after.txt`. Проверка: `git -C .worktrees/tool-reinstall-keeps-old-copy status --short` → только файлы из 1.2.
