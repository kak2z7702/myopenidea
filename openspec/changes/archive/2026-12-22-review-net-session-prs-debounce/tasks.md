# Задачи

Перед началом прочитайте `design.md`. Код только во фронтенде: `src/features/agents/SessionAssets.tsx`, новый `src/features/agents/branchPrRefresh.ts` и тесты. Push, PR и archive делает координатор.

Тяжёлые команды (`pnpm build`, `pnpm tauri dev`, `pnpm dev:app`, полный `pnpm test`, cargo) — только под `lock heavy-build` на доске `/Users/alex/GolandProjects/myopenidea/.agents-2026-12-22.md`. Сначала дождитесь, пока чужой lock снимут; строку `lock` пишите один раз, после работы — `unlock`.

## 1. Рабочее дерево

- [x] 1.1 Из `/Users/alex/GolandProjects/myopenidea`: `git fetch upstream`, затем `git worktree add --no-track -b fix/session-prs-debounce .worktrees/session-prs-debounce upstream/main`. Проверка: `git -C .worktrees/session-prs-debounce branch --show-current` → `fix/session-prs-debounce`.
- [x] 1.2 `pnpm install` в worktree; дальше все команды оттуда. Записать `start` на доску. Проверка: `pnpm vitest run src/features/agents/SessionAssets.test.tsx` → зелёный до правок.

## 2. Тесты, которые падают до правки

В `SessionAssets.test.tsx`, новый `describe("branch pull requests refresh")`. Моки — как в тесте «keeps linking bare numbers as today in a single-repo window»: `isTauri` → true, `call` пропускает промис, `vcsRoots`, `vcsRemotes`, `ghPrList`. События слать через `emitLocalIdeEvent` из `@/platform/ipc`. Таймеры — `vi.useFakeTimers()`, продвигать `await act(() => vi.advanceTimersByTimeAsync(ms))`, в конце `vi.useRealTimers()`. Число вызовов считать после первой загрузки.

- [x] 2.1 Пачка: 10 событий `vcsChanged` подряд по своему репозиторию, затем 2 с → ровно один новый вызов `ghPrList`. Проверка: `pnpm vitest run src/features/agents/SessionAssets.test.tsx` → падает, вызовов 10. Число записать в журнал: оно пойдёт в PR.
- [x] 2.2 Чужой репозиторий: в `vcsRoots` два корня внутри `/work/repos`, у задачи `projectRoot: "/work/repos"` и `cwd` в первом корне; событие по второму, 10 с → новых вызовов нет. Проверка: та же команда → падает.
- [x] 2.3 Событие во время запроса: `ghPrList` висит на отложенном промисе, приходят 3 события, промис завершается, проходит 2 с → один повтор, а не три. Проверка: та же команда → падает.
- [x] 2.4 Охранные, зелёные до и после: первая загрузка без продвижения таймеров; смена `task.status` с `running` на `ready` грузит сразу; событие с корнем проекта приводит к загрузке. Если значение статуса другое, взять его из `isBusy` в `model.ts`. Проверка: та же команда → зелёные.

## 3. Правка

- [x] 3.1 `branchPrRefresh.ts` с `branchPrRefresh` и `concernsRepo` по разделам 1 и 3 `design.md`. Комментарии — только почему нужны потолок ожидания и осторожный фильтр. Проверка: `pnpm typecheck` → без ошибок.
- [x] 3.2 `branchPrRefresh.test.ts`: тишина 2 с; поток событий раз в секунду даёт чтение не позже 10 с после первого; событие во время чтения даёт один повтор; то же после отклонённого `load`; `dispose` снимает таймер и не даёт повторить после идущего чтения. Для `concernsRepo`: свой, чужой известный, неизвестный, корень проекта, `repo === null`, завершающий `/`. Проверка: `pnpm vitest run src/features/agents/branchPrRefresh.test.ts` → зелёный.
- [x] 3.3 Подключить в эффекте `SessionAssets.tsx` по разделу 2. `rootPaths` — через ref, в зависимости не добавлять. Проверка: `pnpm vitest run src/features/agents/SessionAssets.test.tsx` → 2.1–2.4 зелёные.
- [x] 3.4 Тест: событие, размонтирование, 10 с → новых вызовов нет, `vi.getTimerCount()` не больше, чем до события. Проверка: та же команда → зелёный.

## 4. Проверки

- [x] 4.1 `pnpm vitest run src/features/agents` → зелёные.
- [x] 4.2 По одной: `pnpm typecheck`, `pnpm lint`, `pnpm format:check`, `pnpm knip` → без ошибок и без новых предупреждений в изменённых файлах.
- [x] 4.3 `pnpm e2e e2e/agentSessionAssets.spec.ts` → зелёный.

## 5. Проверка в приложении

- [x] 5.1 Под lock: `pnpm dev:app`, порт взять из `pnpm dev:status`. Открыть временный репозиторий с удалённым `origin` на GitHub и веткой `feat/x`, открыть сессию агента. Через `mcp__tauri__ipc_monitor` считать `gh_pr_list`, пока в терминале идёт `for i in 1 2 3 4 5 6 7 8 9 10; do git update-ref refs/heads/tmp-$i HEAD; sleep 0.5; done`. Проверка: после первой загрузки 1–2 вызова. Если провайдера агента нет и сессию открыть нельзя, записать «в приложении не проверяли» и причину; доказательством остаются тесты группы 2.
- [x] 5.2 Остановить приложение, снять lock. Проверка: `pnpm dev:status` → приложения этого worktree нет.

## 6. Завершение

- [x] 6.1 Локальный коммит `perf(agents): read a session's pull requests once per burst of Git changes`. Проверка: `git status --short` пуст, `git log -1 --stat` показывает только файлы из шапки.
- [x] 6.2 Записать в `agent-log.md` change'а: число вызовов до и после из 2.1, вывод проверок, итог 5.1. На доску — `done`. Проверка: записи есть.
