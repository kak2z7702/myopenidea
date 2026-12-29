# Tasks

Ветка `fix/usages-lens-pass-cost-delay` от `upstream/main` 2b2847d3, коммит 2304ea84. Папку `openspec` в ветку PR не добавляем.

- [x] 1. Пауза после правки: большее из 900 мс и длительности прошлого прохода, не больше 10 с. Прерванный проход и проход только по новым строкам после прокрутки паузу не уменьшают.
- [x] 2. Восемь тестов. Проверка: `pnpm vitest run src/editor/lsp/codeLens.test.ts` → на main падают шесть, с правкой проходят все 75.
- [x] 3. Соседний код. `pnpm vitest run src/editor/lsp` → 6725 passed, `src/editor/core/cm` → 5224 passed; typecheck, lint, format:check, knip, build, check:bundle чистые.
- [x] 4. Замер на rust-analyzer до и после, раздел «Замер 2026-12-29» в proposal.md.
- [ ] 5. Весь `pnpm test`, e2e, живое приложение, macOS и Windows. В облаке не запускали, часть покажет CI.
- [x] 6. Свой PR не открывали: коммит 8fcb0e58 добавлен в PR 14820 с аккаунта Алекса, описание обновлено (`pr-14820-addition.md`).
