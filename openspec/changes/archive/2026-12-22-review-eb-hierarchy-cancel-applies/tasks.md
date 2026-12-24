# Задачи

Сначала прочитайте `design.md` и `specs/hierarchy-refactoring/spec.md` в этой папке. Папка `openspec/` лежит в основном дереве `/Users/alex/GolandProjects/myopenidea`, в worktree её нет. Код правим только в worktree. Меняются `src/editor/refactor/hierarchy.ts`, `HierarchyDialog.tsx`, `hierarchy.test.ts` и `e2e/hierarchyRefactor.spec.ts`. Rust не меняется. Коммит, push, PR и archive делает координатор.

Вывод падающих и прошедших тестов записывайте в `agent-log.md` этой папки: он пойдёт в PR.

## 1. Рабочее дерево

- [x] 1.1 Из `/Users/alex/GolandProjects/myopenidea`: `git fetch upstream`, затем `git worktree add --no-track -b fix/hierarchy-cancel .worktrees/hierarchy-cancel upstream/main`. Проверка: `git -C .worktrees/hierarchy-cancel branch --show-current` → `fix/hierarchy-cancel`; `git -C .worktrees/hierarchy-cancel status --short` → пусто.
- [x] 1.2 Строка `start` на доску `/Users/alex/GolandProjects/myopenidea/.agents-2026-12-22.md` через `>>`: ветка и четыре файла. Проверка: `tail -1` доски → ваша строка.
- [x] 1.3 `pnpm install` в worktree. Проверка: `pnpm vitest run src/editor/refactor` → зелёные до правок.

## 2. Тесты, которые падают до правки

Все юниты — в `src/editor/refactor/hierarchy.test.ts`, в блоке «Pull Members Up / Push Members Down». Сигнал передаём пятым аргументом: до правки он лишний, vitest типы не проверяет. Задержанный ответ — `deferred` из `@/test/deferred`. Мок `cancelRequest` вынесите в переменную, чтобы считать вызовы.

- [x] 2.1 Отмена у сервера: `lspHierarchyRefactor` вызван, `abort()`, затем приходит `done([])`. Ждём `{ status: "stay" }`, `applyWorkspaceEdit` не вызван, `cancelRequest` вызван с тем же id, что получила команда. Проверка: `pnpm vitest run src/editor/refactor/hierarchy.test.ts` → тест падает.
- [x] 2.2 То же с `preview = true`: `useLspPopup.getState().popup` пуст. Проверка: та же команда → падает.
- [x] 2.3 То же с ответом, где есть конфликт (`severity: "error"`): `ask` не вызван. Проверка: та же команда → падает.
- [x] 2.4 Отмена, пока открыт «Problems Detected»: `ask` ждёт, `abort()`, затем ответ `continue`. Правки нет. Проверка: та же команда → падает.
- [x] 2.5 Сигнал погашен до вызова: `lspHierarchyRefactor` не вызван, результат `{ status: "stay" }`. Проверка: та же команда → падает.
- [x] 2.6 Сервер ответил ошибкой после `abort()`: результат `{ status: "stay" }` без `error`. Проверка: та же команда → падает.
- [x] 2.7 Охранный: `abort()`, когда `applyWorkspaceEdit` уже вызвана и ждёт. Правка вызвана один раз, `cancelRequest` не вызван, результат `done`. Проверка: та же команда → зелёный до и после.
- [x] 2.8 Охранный: в тесте «previews the edit before applying it when asked» передайте сигнал и погасите его перед `popup.onConfirm()`. Правка применяется. Проверка: та же команда → зелёный до и после.
- [x] 2.9 e2e в `e2e/hierarchyRefactor.spec.ts`: `openDialog(page, "pullUp")`, `stubServer(page, [])`, затем подменить `lsp_hierarchy_refactor` обещанием, которое тест завершит сам с такой же правкой, и `cancel_request` на `() => null`. Refactor, дождаться «Checking for conflicts…» и вызова `lsp_hierarchy_refactor`, Cancel, завершить обещание, подождать 500 мс. Ждём: диалог скрыт, `ipcCalls(page, "apply_workspace_edit")` пуст, `cancel_request` вызван. Проверка: `pnpm e2e e2e/hierarchyRefactor.spec.ts` → новый тест падает на вызове `apply_workspace_edit`, остальные зелёные.

## 3. Правка

- [x] 3.1 `hierarchy.ts`: параметр `signal`, `cancellable`, проверки после ответа, в `catch` и после `confirmConflicts`, общая `applyEdit` из `./signature` вместо локальной. В `onConfirm` превью сигнал не передавать. Комментарий к параметру — как в `changeSignature`. Проверка: `pnpm vitest run src/editor/refactor` → зелёные.
- [x] 3.2 `HierarchyDialog.tsx`: контроллер в `useRef`, гасим в `close` и при размонтировании, в `submit` создаём новый и передаём `run.signal`. Проверка: `pnpm e2e e2e/hierarchyRefactor.spec.ts` → все зелёные.
- [x] 3.3 Просмотреть diff. Проверка: `git diff --stat` → только четыре файла из начала документа.

## 4. Проверки перед сдачей

- [x] 4.1 Проверка: `pnpm typecheck`, `pnpm lint`, `pnpm format:check`, `pnpm knip`, каждая отдельно → без ошибок.
- [x] 4.2 Полный прогон. На доске `/Users/alex/GolandProjects/myopenidea/.agents-2026-12-22.md` дождаться, пока `heavy-build` свободен, дописать `lock`, после прогона `unlock`. Проверка: `pnpm test`, затем `pnpm build` → зелёные. Если упал чужой тест, повторить его отдельно на чистом `upstream/main` и записать результат.
- [x] 4.3 Сверить `specs/hierarchy-refactoring/spec.md` с тем, что получилось. Расхождения записать в `agent-log.md`, спеку без координатора не менять. Проверка: из основного дерева `openspec validate review-eb-hierarchy-cancel-applies --strict` → valid.
- [x] 4.4 Строка `done` на доску. В отчёте: diff по файлам, вывод тестов до и после, отклонения. Проверка: `git -C .worktrees/hierarchy-cancel status --short` → изменены только четыре файла, ничего не закоммичено.
