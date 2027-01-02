# Tasks

## 1. Перевод

- [x] 1.1 Ветка `fix/agent-pages-translated-errors` от `upstream/main`. Переименовать хук и применить его на трёх страницах и в их окнах. Проверка: `grep -n "{error}\|error={error}" src/features/agents/{SkillsPage,InstallSkillDialog,MemoryPage,AgentPluginsPage}.tsx` ничего не находит.
- [x] 1.2 Собрать тексты ошибок из `crates/ide-host/src/ops/agent.rs`, `crates/ide-agent/src/{memory,skill_installer}.rs`, `crates/ide-agent/src/plugins/` и добавить недостающие в en, zh и ru. Проверка: `pnpm vitest run src/platform` проходит, каждый образец узнаёт текст из бэкенда.

## 2. Проверка

- [x] 2.1 Тесты с русским интерфейсом для каждой страницы. Проверка: без 1.1 падают, с ним проходят.
- [x] 2.2 `pnpm typecheck`, `pnpm lint`, `pnpm format:check`, `pnpm knip`, `pnpm vitest run src/features/agents src/platform`.
- [x] 2.3 Посмотреть ошибки в приложении на русском, снять «до» и «после». Сделано на Linux. Ограниченный режим в приложении не проверяли: его текст уже был переведён.

## 3. PR

- [x] 3.1 Текст PR в `pr-drafts/agent-pages-translated-errors.md`, снимки в разделе «How it was verified». Открывать только после «да» Алекса на готовый текст. Открыт: #16218.
