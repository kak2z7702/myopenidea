# Задачи

Сначала прочитайте `proposal.md`, `design.md` и `specs/` в этой папке. Папка change лежит в основном дереве `/Users/alex/GolandProjects/myopenidea`, в worktree её нет. Код правим только в worktree, команды ниже запускаем из его корня, если не сказано иное. Коммит делаете вы. Push, PR и archive делает координатор.

Вывод тестов до правки и после записывайте в `agent-log.md` этой папки: он пойдёт в PR. Номера строк могут съехать, ищите по именам функций.

Тесты работают во временной папке (`Env` в `tests.rs`) с поддельным `npm`. Настоящий npm и папку инструментов OpenIDEA не трогаем.

## 1. Рабочее дерево

- [x] 1.1 Из `/Users/alex/GolandProjects/myopenidea`: `git fetch upstream`, затем `git worktree add --no-track -b fix/npm-prefix-lock .worktrees/npm-prefix-lock upstream/main`. Проверка: `git -C .worktrees/npm-prefix-lock branch -vv --list fix/npm-prefix-lock` → ветка есть, upstream у неё не указан; `git -C .worktrees/npm-prefix-lock status --short` → пусто.
- [x] 1.2 Прочитать доску `/Users/alex/GolandProjects/myopenidea/.agents-<сегодняшняя дата>.md` и дописать через `>>` строку `ЧЧ:ММ | npm-prefix-lock | start | ветка fix/npm-prefix-lock, файлы: crates/ide-tools/src/{lib.rs,tests.rs}`. Проверка: `tail -1` доски → ваша строка; чужих `lock` на эти файлы нет.

## 2. Тесты, которые падают до правки

Каждый тяжёлый прогон идёт под своим `heavy-build` на доске: дождаться, пока последний `lock` закрыт строкой `unlock`, дописать `ЧЧ:ММ | npm-prefix-lock | lock | heavy-build (<что запускаем>)`, после прогона сразу `unlock`. Один прогон на один lock: рядом работают другие сессии.

Все три теста — в `crates/ide-tools/src/tests.rs`, с `#[cfg(unix)]`, рядом с `npm_install_uses_tools_prefix`. Поддельный `npm` — по его образцу, через `env.script`, программы по полным путям (`/bin/mkdir`, `/bin/sleep`). Два npm-инструмента взять такие, которых нет в других тестах файла (например, `oxfmt` и `dprint`, проверить через `grep`): слоты установок общие на процесс.

- [x] 2.1 `npm_tools_are_installed_one_at_a_time`. Поддельный `npm` делает `mkdir` папки-метки, при неудаче дописывает `overlap` в журнал, спит 0,5 с, удаляет метку и создаёт оба инструмента: файл в `node_modules/.bin` и `package.json` с версией. Две установки в `std::thread::scope`. Обе успешны, журнал пуст.
- [x] 2.2 `waiting_for_the_npm_prefix_can_be_cancelled`. Тест держит `replace::lock_tool(&env.root, "npm")`. Установка в другом потоке; после строки `Waiting for another npm install` отменить токен. Результат `ErrorKind::Cancelled`, поддельный `npm` не запускался.
- [x] 2.3 `an_npm_tool_is_not_removed_during_another_npm_install`. Блокировка взята, `node_modules` с инструментом есть. `uninstall` возвращает `ErrorKind::AlreadyExists`, `npm` не запускался, файлы на месте.
- [x] 2.4 Проверка: `cargo nextest run -p ide-tools npm` → три новых теста падают: в первом есть `overlap`, в двух других `npm` запустился.

## 3. Правка

- [x] 3.1 `NPM_LOCK`, `lock_npm` и вызов в `install_npm`. Проверка: `cargo nextest run -p ide-tools npm` → 2.1 и 2.2 зелёные.
- [x] 3.2 Удаление через `lock_tool`. Проверка: та же команда → все зелёные; `git grep -n 'npm-{}' -- crates/ide-tools/src/lib.rs` → пусто.

## 4. Проверки и коммит

- [x] 4.1 Проверка: `cargo fmt --all --check` → без вывода (lock не нужен).
- [x] 4.2 Проверка: `cargo clippy -p ide-tools --all-targets -- -D warnings` → без предупреждений.
- [x] 4.3 Проверка: `cargo nextest run -p ide-tools` → зелёные.
- [x] 4.4 Сверить `specs/tool-installation/spec.md` с результатом, расхождения записать в `agent-log.md`, спеку не менять. Проверка: из основного дерева `openspec validate review-run-npm-prefix-lock --strict` → valid.
- [x] 4.5 Коммит `fix(tools): install npm tools one at a time`. Перед ним `git branch --show-current` → `fix/npm-prefix-lock`. Проверка: `git show --stat HEAD` → только `crates/ide-tools/src/lib.rs` и `tests.rs`; `git status --short` → пусто.
- [x] 4.6 Строка `done` на доску, в отчёте — вывод тестов до и после и отклонения от design. Проверка: `tail -1` доски → ваша строка, своих открытых `lock` нет.
