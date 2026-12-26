# Задачи

Сначала прочитайте `proposal.md`, `design.md` и `specs/` в этой папке. Папка change лежит в основном дереве `/Users/alex/GolandProjects/myopenidea`, в worktree её нет. Код правим только в worktree `/Users/alex/GolandProjects/myopenidea/.worktrees/rv-task-sync` (ветка `fix/agent-task-file-sync`), команды запускаем из его корня, если не сказано иное. Коммит делаете вы. Push, PR и archive делает координатор.

Вывод тестов до правки и после и таблицу замера записывайте в `agent-log.md` этой папки: они пойдут в PR. Номера строк съезжают, ищите по именам функций.

Каждая сборка, тест и замер идут под своим `heavy-build` на доске `/Users/alex/GolandProjects/myopenidea/.agents-<сегодняшняя дата>.md`: дождаться, пока чужой `lock` закрыт, дописать через `>>` строку `ЧЧ:ММ | rv-task-sync | lock | heavy-build (<что запускаем>)`, сразу после прогона — `unlock`.

## 1. Тест, который падает до правки

- [x] 1.1 Проверить ветку и доску. Проверка: `git branch --show-current` → `fix/agent-task-file-sync`; `git status --short` → пусто; на доске нет чужого `lock` на `crates/ide-agent/src/lib.rs` и `tests.rs`.
- [x] 1.2 Обновить базу: `git fetch upstream && git rebase upstream/main`. Проверка: `git merge-base HEAD upstream/main` совпадает с `git rev-parse upstream/main`; `git diff 772d08c8d HEAD -- crates/ide-agent/src/lib.rs` не трогает `write_file`. Если трогает, остановиться и сверить design.
- [x] 1.3 Добавить в `crates/ide-agent/src/tests.rs` тест `a_save_that_cannot_be_flushed_keeps_the_previous_file` из design, рядом с `mark_read_flushes_on_immediate_shutdown`. Проверка: `cargo nextest run -p ide-agent a_save_that_cannot_be_flushed` → тест падает на первом `assert_eq!`: вместо `previous` прочитан пустой файл. Вывод — в `agent-log.md`. Если тест прошёл или упал иначе, остановиться и написать координатору.

## 2. Правка

- [x] 2.1 В `write_file` (`crates/ide-agent/src/lib.rs`): создать `.json.tmp`, записать, `ide_vfs::sync`, закрыть, переименовать. `write_sidecar` не трогать. Проверка: команда из 1.3 → тест зелёный.

## 3. Проверки и коммит

Команды запускаем по одной.

- [x] 3.1 Проверка: `cargo fmt --all --check` → без вывода.
- [x] 3.2 Проверка: `cargo clippy -p ide-agent --all-targets -- -D warnings` → без предупреждений.
- [x] 3.3 Проверка: `cargo nextest run -p ide-agent` → зелёные. Упавший тест перезапустить отдельно и проверить на upstream/main, результат записать в `agent-log.md`.
- [x] 3.4 Коммит `fix(agents): flush task files to disk before replacing them`. Перед ним `git branch --show-current` → `fix/agent-task-file-sync`. Проверка: `git show --stat HEAD` → только `crates/ide-agent/src/lib.rs` и `tests.rs`; `git status --short` → пусто.
- [x] 3.5 Коммит `test(agents): …` (`14fe54eef`): тест про вопрос дочернего агента ждёт `Input` до подписки на конец хода. Проверка: поверх `11d8a71af` тест 0 из 800 под нагрузкой, `cargo nextest run -p ide-agent` три раза подряд зелёный.

## 4. Замер на финальной версии

- [x] 4.1 Собрать `before` и `after` и прогнать их по шагам 1–4 раздела «Замер цены» в design. Проверка: в таблице по пять размеров для каждой версии, у каждого в три раза больше повторов, чем указано в тесте для одного прогона.
- [x] 4.2 Записать таблицу, хеши и условия в `agent-log.md`, убрать временный тест. Проверка: `git status --short` → пусто, `git log -1 --format=%H` совпадает с хешем в журнале.

## 5. Текст PR

- [x] 5.1 Заполнить черновик PR в `design.md` результатами из `agent-log.md`. Проверка: `grep -nE '<(>|failure|result|Mac|version|hash)' design.md` в папке change → пусто; разделы совпадают с `.github/pull_request_template.md`, строка «No visible change» на месте.
- [x] 5.2 Если код поменялся после 4.1 (правка, ребейз с изменениями в `ide-agent` или `ide-vfs`), повторить группы 3 и 4. Проверка: хеш в тексте PR совпадает с `git log -1 --format=%h`. Замер не повторяли: после ребейза `write_file`, `save_locked` и `ide_vfs::sync` те же; в тексте PR указана база замера.

## 6. Перед archive

- [x] 6.1 Сверить `specs/agent-task-storage/spec.md` с тем, что получилось. Проверка: из основного дерева `openspec validate review-agents-task-file-fsync --strict` → valid.
- [x] 6.2 Строка `done` на доску. Проверка: `tail -1` доски → ваша строка, своих открытых `lock` нет.
