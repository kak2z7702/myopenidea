# Задачи

Сначала прочитайте `proposal.md`, `design.md` и `specs/` в этой папке. Папка change лежит в основном дереве `/Users/alex/GolandProjects/myopenidea`, в worktree её нет. Код правим только в worktree, команды ниже запускаем из его корня, если не сказано иное. Коммит делаете вы. Push, PR и archive делает координатор.

Вывод тестов до правки и после записывайте в `agent-log.md` этой папки: он пойдёт в PR. Номера строк могут съехать, ищите по именам функций.

## 1. Рабочее дерево

- [x] 1.1 Из `/Users/alex/GolandProjects/myopenidea`: `git fetch upstream`, затем `git worktree add --no-track -b fix/lazy-view-retry .worktrees/lazy-view-retry upstream/main`. Проверка: `git -C .worktrees/lazy-view-retry branch -vv --list fix/lazy-view-retry` → ветка есть, upstream у неё не указан; `git -C .worktrees/lazy-view-retry status --short` → пусто.
- [x] 1.2 Прочитать доску `/Users/alex/GolandProjects/myopenidea/.agents-<сегодняшняя дата>.md` и дописать через `>>` строку `ЧЧ:ММ | lazy-view-retry | start | ветка fix/lazy-view-retry, файлы: src/ui/{lazy.tsx,lazy.test.tsx}`. Проверка: `tail -1` доски → ваша строка; чужих `lock` на эти файлы нет.
- [x] 1.3 `pnpm install` в worktree. Проверка: `pnpm vitest run src/ui/lazy.test.tsx` → зелёные до правок.

## 2. Тесты, которые падают до правки

Новый `describe("lazyComponent")` в `src/ui/lazy.test.tsx`: поддельные таймеры, `setup()` и `view()` из этого же файла, `console.error` заглушить через `vi.spyOn`. Время двигать внутри `act`.

- [x] 2.1 `loads a view again after a failed load`: загрузчик падает один раз, потом отвечает. После рендера пусто, через 1 секунду содержимое на экране, вызовов два.
- [x] 2.2 `stops after the last retry`: загрузчик падает всегда. Через минуту вызовов четыре, ещё через минуту столько же.
- [x] 2.3 `does not load again once unmounted`: загрузчик падает, компонент размонтирован до конца паузы. Через минуту вызов один. Это охранный тест, он зелёный и до правки.
- [x] 2.4 Проверка: `pnpm vitest run src/ui/lazy.test.tsx` → падают ровно 2.1 и 2.2, вызов там один.

## 3. Правка

- [x] 3.1 `RETRY_DELAYS`, `attempt` и таймер в `LazyComponent` по design.md. Проверка: `pnpm vitest run src/ui/lazy.test.tsx` → все зелёные.

## 4. Проверки и коммит

- [x] 4.1 Проверка: `pnpm typecheck`, `pnpm lint`, `pnpm format:check`, `pnpm knip`, каждая отдельно → без ошибок.
- [x] 4.2 Каждый тяжёлый прогон идёт под своим `heavy-build` на доске: дождаться, пока последний `lock` закрыт строкой `unlock`, дописать `ЧЧ:ММ | lazy-view-retry | lock | heavy-build (<что запускаем>)`, после прогона сразу `unlock`. Один прогон на один lock: рядом работают другие сессии. `lazyComponent` используют все фичи, поэтому нужен полный прогон. Проверка: `pnpm test` → зелёные; упавший чужой тест повторить отдельно и записать результат.
- [x] 4.3 Под отдельным lock. Проверка: `CI=1 pnpm e2e e2e/boot.spec.ts e2e/toolwindows.spec.ts` → зелёные.
- [x] 4.4 Под отдельным lock. Проверка: `pnpm build` → без ошибок.
- [x] 4.5 Сверить `specs/view-loading/spec.md` с результатом, расхождения записать в `agent-log.md`, спеку не менять. Проверка: из основного дерева `openspec validate review-ui-lazy-view-retry --strict` → valid.
- [x] 4.6 Коммит `fix(ui): load a view again when its code failed to load`. Перед ним `git branch --show-current` → `fix/lazy-view-retry`. Проверка: `git show --stat HEAD` → только `src/ui/lazy.tsx` и `src/ui/lazy.test.tsx`; `git status --short` → пусто.
- [x] 4.7 Строка `done` на доску, в отчёте — вывод тестов до и после и отклонения от design. Проверка: `tail -1` доски → ваша строка, своих открытых `lock` нет.
