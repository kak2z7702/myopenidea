## 1. Фишка

- [x] 1.1 Тест фишки в `src/features/agents/`, который падает до правки: два агента одного типа различимы, тип вторым текстом, без описания остаётся тип, одинаковые title и description не дублируются, подсказка. Проверка: `pnpm vitest run <файл теста>` на неизменённом компоненте → красный.
- [x] 1.2 Подписи и подсказка в `WorkingSubagents`, стили `.subagentChip*`. Проверка: `pnpm vitest run src/features/agents` → зелёный.

## 2. Проверки и кадры

- [x] 2.1 Статические проверки. Проверка: `pnpm typecheck && pnpm lint && pnpm format:check && pnpm knip` → без ошибок.
- [x] 2.2 Полный прогон и сборка. Проверка: `pnpm build` → зелёный; `pnpm test` → сбоев из-за этой правки нет. Прогон не зелёный: 38606 тестов прошли, сбоев три. `settingsPages` и `perf/lib/causality.test.ts` прошли при повторе. `todo.test.ts > bounds a non-ASCII keyword` падает и на чистом `upstream/main` `78488c79b` (Node 26).
- [x] 2.3 Агентские e2e. Проверка: `pnpm e2e <агентские спеки> --workers=2` → зелёные.
- [x] 2.4 Кадры «до» и «после» на e2e-стенде, фокус и имя кнопки. Проверка: кадры в `/tmp/subagent-chip-description/` → просмотрены глазами.
- [x] 2.5 Локальный коммит в `feat/subagent-chip-description`. Проверка: `git show --stat HEAD` → только файлы этого change.

## 3. Сверка

- [x] 3.1 Сверить delta с итогом apply. Проверка: `openspec validate subagent-chip-description` → valid.
