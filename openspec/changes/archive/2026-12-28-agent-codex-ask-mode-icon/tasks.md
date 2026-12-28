# Tasks

Работаем в отдельном worktree от свежего `upstream/main`, ветку заводим с `--no-track`. Папку `openspec` в ветку PR не добавляем.

## 1. Падающие тесты

- [x] 1.1 В `agents.test.ts`: пять режимов Codex дают `eye`, `lock`, `run`, `toolwindow-inspection`, `unlock`; `ask` без агента и у `cursor` даёт `eye`. Проверка: `pnpm vitest run src/features/agents/agents.test.ts` → до правки падает на `ask` у Codex, вывод сохранён для PR.
- [x] 1.2 В `ConfigPickers.test.tsx`: у провайдера `codex` и у копии с `base: "codex"` в открытом списке у Ask замок, у Read-only глаз; то же у Ask, когда он в списке один. Проверка: `pnpm vitest run src/features/agents/ConfigPickers.test.tsx` → до правки падает, вывод сохранён для PR.

## 2. Правка

- [x] 2.1 До правки снять список режимов Codex для 3.3. Проверка: четыре снимка (Islands Light и Islands Dark, обычное и узкое окно) лежат вне репозитория.
- [x] 2.2 `modeIcon` принимает базового агента, `ConfigPickers` передаёт его в список режимов и в кнопку настроек (design.md, решение 1). Проверка: `pnpm vitest run src/features/agents` → проходит, `commitMessage.test.ts` без изменений.
- [x] 2.3 Поправить описание Ask в `crates/ide-agent/src/native/codex/translate.rs` (design.md, решение 2). Проверка: `cargo nextest run -p ide-agent` → проходит; `git grep "asks before running commands it doesn't trust"` → пусто.

## 3. Проверки перед PR

- [x] 3.1 Фронтенд, по одной команде. Проверка: `pnpm typecheck`, `pnpm lint`, `pnpm format:check`, `pnpm knip`, `pnpm test`, `pnpm build`, `pnpm e2e e2e/agentComposerPopup.spec.ts --workers=1` (на нагруженной машине параллельные воркеры не дожидаются загрузки) → всё проходит.
- [x] 3.2 Rust, по одной команде. Проверка: `cargo fmt --all --check`, `cargo clippy -p ide-agent --all-targets -- -D warnings`, `cargo nextest run -p ide-agent` (правка в Rust только в строке этого crate, весь workspace гоняет CI) → всё проходит.
- [x] 3.3 Снять открытый список режимов Codex после правки в тех же состояниях, что в 2.1; в узком окне ещё и кнопку настроек с выбранным Ask. Проверка: пары «до» и «после» в Islands Light и Islands Dark, в обычном и узком окне → у Ask замок, новое описание читается, раскладка не поехала; снимков нет в `git status`.

## 4. Сверка перед archive

- [x] 4.1 Сверить delta с тем, что вышло в работе. Проверка: `openspec validate agent-codex-ask-mode-icon --strict` → change валиден, у каждого scenario есть тест или снимок.
