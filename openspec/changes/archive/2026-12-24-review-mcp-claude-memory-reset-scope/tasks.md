# Задачи

Сначала прочитайте `proposal.md`, `design.md` и `specs/` в этой папке. Папка change лежит в основном дереве `/Users/alex/GolandProjects/myopenidea`, в worktree её нет. Код правим только в worktree, команды ниже запускаем из его корня, если не сказано иное. Коммит делаете вы. Push, PR и archive делает координатор.

Вывод тестов до правки и после записывайте в `agent-log.md` этой папки: он пойдёт в PR. Номера строк могут съехать, ищите по именам функций.

Тесты работают только во временных папках: домашнюю папку передаём в функцию параметром. Настоящие `~/.claude` и `~/.codex` не читаем и не меняем, приложение не запускаем.

## 1. Рабочее дерево

- [x] 1.1 Из `/Users/alex/GolandProjects/myopenidea`: `git fetch upstream`, затем `git worktree add --no-track -b fix/memory-reset-links .worktrees/memory-reset-links upstream/main`. Проверка: `git -C .worktrees/memory-reset-links branch -vv --list fix/memory-reset-links` → ветка есть, upstream у неё не указан; `git -C .worktrees/memory-reset-links status --short` → пусто.
- [x] 1.2 Прочитать доску `/Users/alex/GolandProjects/myopenidea/.agents-<сегодняшняя дата>.md` и дописать через `>>` строку `ЧЧ:ММ | memory-reset-links | start | ветка fix/memory-reset-links, файлы: crates/ide-agent/src/memory.rs`. Проверка: `tail -1` доски → ваша строка; чужих `lock` на эти файлы нет.

## 2. Тесты, которые падают до правки

Каждый тяжёлый прогон идёт под своим `heavy-build` на доске: дождаться, пока последний `lock` закрыт строкой `unlock`, дописать `ЧЧ:ММ | memory-reset-links | lock | heavy-build (<что запускаем>)`, после прогона сразу `unlock`. Один прогон на один lock: рядом работают другие сессии.

Оба теста — в `mod tests` файла `crates/ide-agent/src/memory.rs`, рядом с `create_promote_delete_and_reset_roundtrip`. Файлы создаём готовым помощником `write`, `home` и `ws` лежат в `tempfile::tempdir()`.

- [x] 2.1 `reset_leaves_files_behind_links`, с `#[cfg(unix)]`, ссылки через `std::os::unix::fs::symlink`.
  - Claude: в `home/.claude/settings.json` записано `{"autoMemoryDirectory":"~/notes"}`. В `home/notes` лежат `MEMORY.md`, `topics/a.md`, ссылка `linked` на папку `outside` и ссылка `target.md` на файл `outside/target.md`. В `outside` лежат `keep.md` и `target.md`. Сброс `"claude"` возвращает 3, `MEMORY.md`, `topics/a.md` и ссылка `target.md` удалены, оба файла в `outside` целы.
  - Codex: в `home/.codex/memories` лежат `MEMORY.md` и ссылка `linked` на `outside`. Сброс `"codex"` возвращает 1, файлы в `outside` целы.
  - Папка памяти как ссылка: `home/notes` заменить ссылкой на папку `shared` с `MEMORY.md`. Сброс `"claude"` возвращает 1, `shared/MEMORY.md` удалён.
- [x] 2.2 `reset_refuses_the_home_folder`, на всех ОС. `autoMemoryDirectory` равен `"~/"`, в `home` лежат `README.md` и `docs/a.md`, заметка проекта — в `home/.claude/projects/<ключ>/memory/note.md` (ключ считать как в соседнем тесте, через `history::escape`). Сброс `"claude"` возвращает `Err`, все три файла на месте.
- [x] 2.3 Проверка: `cargo nextest run -p ide-agent memory::tests` → падают ровно два новых теста: в первом пропал `keep.md`, во втором пришёл `Ok`.

## 3. Правка

- [x] 3.1 Добавить `resettable_notes` и вызвать её в ветках `"claude"` и `"codex"`. Проверка: `git diff` → `files_matching_suffix` и `markdown_files` не изменились.
- [x] 3.2 В ветку `"claude"` добавить отказ для домашней папки до цикла удаления. Проверка: `cargo nextest run -p ide-agent memory::tests` → все зелёные, включая `create_promote_delete_and_reset_roundtrip`.

## 4. Проверки и коммит

- [x] 4.1 Проверка: `cargo fmt --all --check` → без вывода (lock не нужен).
- [x] 4.2 Проверка: `cargo clippy -p ide-agent --all-targets -- -D warnings` → без предупреждений.
- [x] 4.3 Проверка: `cargo nextest run -p ide-agent` → зелёные. Если упал чужой тест, повторить его отдельно и записать результат в журнал.
- [x] 4.4 Сверить `specs/agent-auto-memory/spec.md` с результатом, расхождения записать в `agent-log.md`, спеку не менять. Проверка: из основного дерева `openspec validate review-mcp-claude-memory-reset-scope --strict` → valid.
- [x] 4.5 Коммит `fix(agents): keep files behind links and in the home folder on a memory reset`. Перед ним `git branch --show-current` → `fix/memory-reset-links`. Проверка: `git show --stat HEAD` → один файл `crates/ide-agent/src/memory.rs`; `git status --short` → пусто.
- [x] 4.6 Строка `done` на доску, в отчёте — вывод тестов до и после и отклонения от design. Проверка: `tail -1` доски → ваша строка, своих открытых `lock` нет.
