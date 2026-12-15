# Не прерывать установку или удаление NuGet-пакета по завершении сборки .NET

Тип — исправление ошибки. Нашли при статическом ревью `main`. Путь в коде подтверждён, в приложении не воспроизводили.

## Проблема

1. Пользователь запускает Build для проекта. `buildDotnet` отдаёт его в `build.dotnetCommand` (`src/features/dotnet/store.ts:238`), а это не ставит `useDotnet.busy`, поэтому окно NuGet остаётся доступным.
2. Пока сборка идёт, пользователь нажимает Install или Remove в окне NuGet. `changePackage` запускает `task(...)` (`store.ts:301-345`): создаётся `AbortController` A, запускаются `dotnet add <proj> package X` (или `remove`), затем `restore` и `list`.
3. Сборка успешно заканчивается. `onDone` вызывает `task(...)`, чтобы пересчитать модель проекта (`store.ts:228-237`).
4. Здесь расходится: `task` первым делом делает `controller?.abort()` (`store.ts:127-128`) и прерывает A. `dotnet()` на `abort` вызывает `runStop(id)` (`src/platform/dotnet.ts:92-103`), и процесс `dotnet add` или `dotnet restore` убивается посреди работы.
5. В `catch` задачи A проверка `current === generation` уже ложна (`store.ts:140`), поэтому ошибка не показывается. Список NuGet не обновляется, пользователь не узнаёт, что изменение пакета прервано. Файл проекта может остаться изменённым без restore или не измениться вовсе.

То же происходит, если во время операции с пакетом сработает «Reload .NET Workspace» (`reloadDotnet`) или первое сканирование из контекстного действия (`ensureDotnetModel`).

Где именно проблема: фоновый пересчёт модели и изменяющая операция делят один контроллер отмены, и фоновая задача молча отменяет изменяющую.

## Что меняем

Вариантов два, выбираем при реализации:

- Изменяющие задачи (`changePackage`, `installTrx`) получают свой контроллер, который отменяет только «Cancel .NET Operation». Фоновые пересчёты их не трогают.
- Или фоновый пересчёт после сборки встаёт в очередь и ждёт окончания текущей задачи, а не прерывает её.

В обоих случаях, если изменяющую операцию всё-таки прервали не по воле пользователя, показываем сообщение.

## Не меняется

- Сами команды `dotnet add/remove/restore/list` и их аргументы.
- «Cancel .NET Operation» по-прежнему отменяет текущую операцию.
- Пересчёт модели после сборки остаётся, меняется только порядок.

## Критерий проверки

Vitest с отложенным моком `dotnet()`: вызываем `changePackage`, затем `onDone(true)` из `buildDotnet`, проверяем, что сигнал первой задачи не прерван. Сейчас прерван, тест падает до фикса.

## Открытые вопросы

- Не проверяли, блокирует ли UI окно NuGet каким-то другим способом во время сборки.
- Какой из двух вариантов предпочтительнее — вопрос к мейнтейнеру; очередь проще, но задерживает обновление модели после сборки.

## Текст для GitHub issue

Title: A finished .NET build silently aborts an in-flight NuGet add/remove

**Summary**

All .NET store tasks share one `AbortController`. When a build finishes, its `onDone` starts a re-evaluation task, which aborts whatever task is running, including a NuGet install/remove started meanwhile. The `dotnet add`/`restore` process is killed and the error is suppressed. Found by static review of `main`; the code path is confirmed, not reproduced in the app.

**Mechanism**

1. The user starts Build; `buildDotnet` runs it via `build.dotnetCommand` (`src/features/dotnet/store.ts:238`), which does not set `useDotnet.busy`, so the NuGet window stays enabled.
2. During the build the user clicks Install/Remove. `changePackage` (`store.ts:301-345`) starts `task(...)` with controller A and runs `dotnet add|remove`, then `restore` and `list`.
3. The build succeeds; `onDone` calls `task(...)` to re-evaluate the project (`store.ts:228-237`).
4. `task` calls `controller?.abort()` (`store.ts:127-128`), aborting A. `dotnet()` handles abort with `runStop(id)` (`src/platform/dotnet.ts:92-103`), killing the process mid-way.
5. A's `catch` sees `current !== generation` (`store.ts:140`) and shows nothing. The package list isn't refreshed; the project file may be changed without restore, or unchanged.

The same happens with "Reload .NET Workspace" (`reloadDotnet`) or a context action's first scan (`ensureDotnetModel`) during a package operation.

**Expected vs actual**

- Expected: a background re-evaluation does not cancel a mutating package operation, or the user is told it was interrupted.
- Actual: the operation is killed and no error is shown.

**Proposed fix**

- Give mutating tasks (`changePackage`, `installTrx`) their own controller that only "Cancel .NET Operation" aborts; or
- queue post-build re-evaluation until the current task ends instead of aborting it.

**How to verify**

A vitest with a deferred `dotnet()` mock: call `changePackage`, then trigger `buildDotnet`'s `onDone(true)`, and assert the first task's signal is not aborted. It is aborted today. Not reproduced in the running app.

## Решение

- Решение: берём с поправкой
- Приоритет: P2, сложность M
- Что поправить в proposal перед apply: сборка solution исключена; отдельный restore после изменения выполняется при Remove; сценарий с `ensureDotnetModel()` не подтверждён (при загруженной модели сразу выходит). Опасен именно `reloadDotnet()`. Сериализовать пересчёты относительно мутации, объединять отложенные обновления, сохранить Cancel и сброс при смене проекта. Два независимых контроллера создадут гонку записи общей модели. `installTrx` уже делегирует `changePackage`. Сохранить вызов `onDone` из `build/index.ts:205`.
- Порядок и зависимости: независимо, можно параллельно. Общий файл `src/features/dotnet/store.ts`, возможно `index.ts`, каталоги `en.json` и `zh.json`. С review-x-build-console-batch-append: область Build, там сохранить `onDone`.
- Не проверено: фактическое повреждение проекта или пакетов. Оснований для P0 нет.
