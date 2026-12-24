# Задачи

Сначала прочитайте `proposal.md`, `design.md` и `specs/` в этой папке. Папка change лежит в основном дереве `/Users/alex/GolandProjects/myopenidea`, в worktree её нет. Код правим только в worktree, команды ниже запускаем из его корня, если не сказано иное. Коммит делаете вы. Push, PR и archive делает координатор.

Вывод тестов до правки и после записывайте в `agent-log.md` этой папки: он пойдёт в PR. Номера строк могут съехать, ищите по именам функций.

## 1. Рабочее дерево

- [x] 1.1 Из `/Users/alex/GolandProjects/myopenidea`: `git fetch upstream`, затем `git worktree add --no-track -b fix/nuget-survives-build .worktrees/nuget-survives-build upstream/main`. Проверка: `git -C .worktrees/nuget-survives-build branch -vv --list fix/nuget-survives-build` → ветка есть, upstream у неё не указан; `git -C .worktrees/nuget-survives-build status --short` → пусто.
- [x] 1.2 Прочитать доску `/Users/alex/GolandProjects/myopenidea/.agents-<сегодняшняя дата>.md` и дописать через `>>` строку `ЧЧ:ММ | nuget-survives-build | start | ветка fix/nuget-survives-build, файлы: src/features/dotnet/{store.ts,store.test.ts}`. Проверка: `tail -1` доски → ваша строка; чужих `lock` на эти файлы нет.
- [x] 1.3 `pnpm install` в worktree. Проверка: `pnpm vitest run src/features/dotnet` → зелёные до правок. Тесты `*.cli.test.ts` зависят от установленного `dotnet`; если падают они, записать это в журнал как исходное состояние.

## 2. Тесты, которые падают до правки

Новый `describe` в `src/features/dotnet/store.test.ts`. Проект и начальное состояние — как в `describe("Build, Clean and Restore run in the Build window (#7853)")`. Заглушка `build.dotnetCommand` в этом файле уже есть, она сразу вызывает `onDone`. `evaluateProject` и `dotnet` подменяем через `vi.spyOn(platform, …)`.

- [x] 2.1 «A finished build leaves a running package change alone».
  - `dotnet` для аргументов с `add` запоминает `signal` и возвращает промис, который тест завершит сам. Как настоящая функция, он отклоняется по событию `abort`. Для `list` возвращается JSON с одним пакетом.
  - Запустить `changePackage("Demo", "1.0.0")`, затем `buildDotnet("build", path)`, оба без `await`. Дождаться через `vi.waitFor`, что команда сборки записана, и пропустить один `setTimeout(0)`.
  - `signal.aborted` ложно, `evaluateProject` ещё не вызывалась.
  - Завершить `add`, дождаться обоих промисов. В `packages` есть `Demo`, `busy` ложно, `evaluateProject` вызвана дважды: установкой и пересчётом.
- [x] 2.2 «Skips the evaluation when another project opened meanwhile». Начало то же, но `restore` с колбэком `audit`. Пока установка идёт, сменить `root` в `useProject` и вызвать `resetDotnet()`. После завершения промисов `evaluateProject` и `audit` не вызывались. Прежний проект вернуть в `afterEach`.
- [x] 2.3 Проверка: `pnpm vitest run src/features/dotnet/store.test.ts` → падают ровно два новых теста, в первом `signal.aborted` истинно. Если второй до правки проходит, записать это в журнал и оставить его как охранный.

## 3. Правка

- [x] 3.1 `store.ts`: функция `taskEnd`, запомненный `root` и цикл ожидания прямо в `onDone` по design.md. Не выносить цикл в async-помощник: тогда две сборки, ждущие одну установку, выходят из ожидания вместе, и вторая отменяет пересчёт первой. На этот случай в `store.test.ts` есть третий тест «Evaluates after each of two builds that ended during the change». Проверка: `pnpm vitest run src/features/dotnet/store.test.ts` → все зелёные.
- [x] 3.2 Проверка: `pnpm vitest run src/features/dotnet src/features/build` → зелёные, кроме записанного в 1.3.

## 4. Проверки и коммит

- [x] 4.1 Проверка: `pnpm typecheck`, `pnpm lint`, `pnpm format:check`, `pnpm knip`, каждая отдельно → без ошибок.
- [x] 4.2 Каждый тяжёлый прогон идёт под своим `heavy-build` на доске: дождаться, пока последний `lock` закрыт строкой `unlock`, дописать `ЧЧ:ММ | nuget-survives-build | lock | heavy-build (<что запускаем>)`, после прогона сразу `unlock`. Один прогон на один lock: рядом работают другие сессии. Проверка: `CI=1 pnpm e2e e2e/dotnetBuild.spec.ts e2e/dotnetDependencies.spec.ts e2e/nugetAudit.spec.ts e2e/nugetCentral.spec.ts e2e/nugetSources.spec.ts` → зелёные.
- [x] 4.3 Под отдельным lock. Проверка: `pnpm build` → без ошибок.
- [x] 4.4 Сверить `specs/nuget-packages/spec.md` с результатом, расхождения записать в `agent-log.md`, спеку не менять. Проверка: из основного дерева `openspec validate review-feat-b-dotnet-build-aborts-nuget --strict` → valid.
- [x] 4.5 Коммит `fix(dotnet): let a package change finish when a build ends`. Перед ним `git branch --show-current` → `fix/nuget-survives-build`. Проверка: `git show --stat HEAD` → два файла в `src/features/dotnet`; `git status --short` → пусто.
- [x] 4.6 Строка `done` на доску, в отчёте — вывод тестов до и после и отклонения от design. Проверка: `tail -1` доски → ваша строка, своих открытых `lock` нет.
