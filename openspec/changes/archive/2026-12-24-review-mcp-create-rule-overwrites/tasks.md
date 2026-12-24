# Задачи

Сначала прочитайте `proposal.md`, `design.md` и `specs/` в этой папке. Папка change лежит в основном дереве `/Users/alex/GolandProjects/myopenidea`, в worktree её нет. Код правим только в worktree, команды ниже запускаем из его корня, если не сказано иное. Коммит делаете вы. Push, PR и archive делает координатор.

Вывод тестов до правки и после записывайте в `agent-log.md` этой папки: он пойдёт в PR. Номера строк могут съехать, ищите по именам функций.

Тест работает только во временной папке: проект и домашнюю папку передаём в функцию параметрами. Настоящие `~/.claude`, `~/.copilot` и `~/.codex` не читаем и не меняем, приложение не запускаем.

## 1. Рабочее дерево

- [x] 1.1 Из `/Users/alex/GolandProjects/myopenidea`: `git fetch upstream`, затем `git worktree add --no-track -b fix/create-rule-keeps-existing .worktrees/create-rule-keeps-existing upstream/main`. Проверка: `git -C .worktrees/create-rule-keeps-existing branch -vv --list fix/create-rule-keeps-existing` → ветка есть, upstream у неё не указан; `git -C .worktrees/create-rule-keeps-existing status --short` → пусто.
- [x] 1.2 Прочитать доску `/Users/alex/GolandProjects/myopenidea/.agents-<сегодняшняя дата>.md` и дописать через `>>` строку `ЧЧ:ММ | create-rule-keeps-existing | start | ветка fix/create-rule-keeps-existing, файл crates/ide-agent/src/memory.rs`. Проверка: `tail -1` доски → ваша строка; чужого `lock` на `memory.rs` нет.

## 2. Тест, который падает до правки

Каждый тяжёлый прогон идёт под своим `heavy-build` на доске: дождаться, пока последний `lock` закрыт строкой `unlock`, дописать `ЧЧ:ММ | create-rule-keeps-existing | lock | heavy-build (<что запускаем>)`, после прогона сразу `unlock`. Один прогон на один lock: рядом работают другие сессии.

- [x] 2.1 В `mod tests` файла `crates/ide-agent/src/memory.rs`, рядом с `create_promote_delete_and_reset_roundtrip`: `creating_a_rule_keeps_the_existing_file`.
  - `ws` и `home` лежат в `tempfile::tempdir()`, файлы создаёт готовый помощник `write`.
  - По очереди: Claude Rule в проекте (`ws/.claude/rules/testing.md`), Claude Rule глобально (`home/.claude/rules/testing.md`), Copilot Instruction в проекте (`ws/.github/instructions/testing.instructions.md`), Cursor Rule в проекте (`ws/.cursor/rules/testing.mdc`). Файл с текстом `mine` уже есть.
  - `create_memory` с именем `testing` возвращает `Err`, в тексте есть `already exists`, в файле по-прежнему `mine`.
  - С именем `testing-2` возвращает `Ok`, новый файл содержит введённый текст.
  - `AGENTS.md` с текстом `mine`: создание возвращает `Ok`, в файле и `mine`, и новый текст.
- [x] 2.2 Проверка: `cargo nextest run -p ide-agent memory::tests` → падает только новый тест, `create_memory` вернула `Ok`.

## 3. Правка

- [x] 3.1 `create_memory` по design.md. Проверка: `cargo nextest run -p ide-agent memory::tests` → все зелёные.

## 4. Проверки и коммит

- [x] 4.1 Проверка: `cargo fmt --all --check` → без вывода (lock не нужен).
- [x] 4.2 Проверка: `cargo clippy -p ide-agent --all-targets -- -D warnings` → без предупреждений.
- [x] 4.3 Проверка: `cargo nextest run -p ide-agent` → зелёные. Если упал чужой тест, повторить его отдельно и записать результат в журнал.
- [x] 4.4 Сверить `specs/agent-rules/spec.md` с результатом, расхождения записать в `agent-log.md`, спеку не менять. Проверка: из основного дерева `openspec validate review-mcp-create-rule-overwrites --strict` → valid.
- [x] 4.5 Коммит `fix(agents): keep an existing rule when a new one has the same name`. Перед ним `git branch --show-current` → `fix/create-rule-keeps-existing`. Проверка: `git show --stat HEAD` → один файл `crates/ide-agent/src/memory.rs`; `git status --short` → пусто.
- [x] 4.6 Строка `done` на доску, в отчёте — вывод тестов до и после и отклонения от design. Проверка: `tail -1` доски → ваша строка, своих открытых `lock` нет.
