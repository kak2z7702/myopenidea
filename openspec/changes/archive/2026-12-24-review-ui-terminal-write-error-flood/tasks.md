# Задачи

Сначала прочитайте `proposal.md`, `design.md` и `specs/` в этой папке. Папка change лежит в основном дереве `/Users/alex/GolandProjects/myopenidea`, в worktree её нет. Код правим только в worktree, команды ниже запускаем из его корня, если не сказано иное. Коммит делаете вы. Push, PR и archive делает координатор.

Вывод тестов до правки и после записывайте в `agent-log.md` этой папки: он пойдёт в PR. Номера строк могут съехать, ищите по именам функций.

## 1. Рабочее дерево

- [x] 1.1 Из `/Users/alex/GolandProjects/myopenidea`: `git fetch upstream`, затем `git worktree add --no-track -b fix/terminal-write-error .worktrees/terminal-write-error upstream/main`. Проверка: `git -C .worktrees/terminal-write-error branch -vv --list fix/terminal-write-error` → ветка есть, upstream у неё не указан; `git -C .worktrees/terminal-write-error status --short` → пусто.
- [x] 1.2 Прочитать доску `/Users/alex/GolandProjects/myopenidea/.agents-<сегодняшняя дата>.md` и дописать через `>>` строку `ЧЧ:ММ | terminal-write-error | start | ветка fix/terminal-write-error, файлы: src/features/terminal/{session.ts,session.test.ts}`. Проверка: `tail -1` доски → ваша строка; чужих `lock` на эти файлы нет.
- [x] 1.3 `pnpm install` в worktree. Проверка: `pnpm vitest run src/features/terminal` → зелёные до правок.

## 2. Тест, который падает до правки

- [x] 2.1 В `session.test.ts` рядом с `shows rejected terminal input instead of silently discarding it`: `shows one error per terminal while input keeps failing`.
  - `workbench.notify` вызывает настоящую `notify` из `@/workbench/notificationStore`, `termWrite` всегда отклоняется.
  - Две сессии с разными `key`. В первую отправить три ввода, каждый раз дожидаясь через `vi.waitFor` следующего вызова `workbench.notify`; во вторую один.
  - В `useNotifications.getState().items` две записи с заголовком `Cannot write to terminal`.
  - После теста очистить `useNotifications`, сбросить `workbench.notify` и `termWrite`, закрыть сессии.
- [x] 2.2 Проверка: `pnpm vitest run src/features/terminal/session.test.ts` → падает только новый тест: записей четыре.

## 3. Правка

- [x] 3.1 `key` в `TerminalSession.write`, ожидаемый аргумент в соседнем тесте. Проверка: `pnpm vitest run src/features/terminal` → зелёные.

## 4. Проверки и коммит

- [x] 4.1 Проверка: `pnpm typecheck`, `pnpm lint`, `pnpm format:check`, `pnpm knip`, каждая отдельно → без ошибок.
- [x] 4.2 Каждый тяжёлый прогон идёт под своим `heavy-build` на доске: дождаться, пока последний `lock` закрыт строкой `unlock`, дописать `ЧЧ:ММ | terminal-write-error | lock | heavy-build (<что запускаем>)`, после прогона сразу `unlock`. Один прогон на один lock: рядом работают другие сессии. Проверка: `CI=1 pnpm e2e e2e/terminal-ui.spec.ts e2e/terminal-clipboard.spec.ts e2e/terminal-composition.spec.ts e2e/terminal-paste-escape.spec.ts` → зелёные.
- [x] 4.3 Сверить `specs/terminal-input/spec.md` с результатом, расхождения записать в `agent-log.md`, спеку не менять. Проверка: из основного дерева `openspec validate review-ui-terminal-write-error-flood --strict` → valid.
- [x] 4.4 Коммит `fix(terminal): show one error while a terminal rejects input`. Перед ним `git branch --show-current` → `fix/terminal-write-error`. Проверка: `git show --stat HEAD` → только два файла в `src/features/terminal`; `git status --short` → пусто.
- [x] 4.5 Строка `done` на доску, в отчёте — вывод тестов до и после и отклонения от design. Проверка: `tail -1` доски → ваша строка, своих открытых `lock` нет.
