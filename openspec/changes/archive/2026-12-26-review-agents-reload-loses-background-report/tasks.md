# Задачи

Код — в worktree `.worktrees/rv-task-sync`, ветка `fix/reload-after-background-task` от upstream/main. Вывод тестов и черновик PR — в `agent-log.md`.

## 1. Тест и правка

- [x] 1.1 Тест в `crates/ide-agent/src/tests.rs`: удерживаем сохранение в конце хода lock файла задачи. Проверка: `cargo nextest run -p ide-agent a_background_task_ending` → падает до правки.
- [x] 1.2 Правка в `run_with_recovery` (`crates/ide-agent/src/lib.rs`). Проверка: та же команда → зелёный.
- [x] 1.3 Проверка: `per_session_mcp_overrides_…` по 100 раз до и после → после падений нет.

## 2. Проверки и коммит

- [x] 2.1 Проверка: `cargo fmt --all --check`, `cargo clippy -p ide-agent --all-targets -- -D warnings`, `cargo nextest run -p ide-agent` → чисто.
- [x] 2.2 Коммит `fix(agents): keep the session for a background task's report when the turn ends`. Проверка: `git show --stat HEAD` → только `crates/ide-agent`.
- [x] 2.3 Временно добавить коммит `828e861ec`. Проверка: `per_session_mcp_overrides_…` 100 раз → 0 падений; временной ветки не осталось.

## 3. Перед archive

- [x] 3.1 Сверить delta с итогами apply. Проверка: `openspec validate review-agents-reload-loses-background-report --strict` → valid.
