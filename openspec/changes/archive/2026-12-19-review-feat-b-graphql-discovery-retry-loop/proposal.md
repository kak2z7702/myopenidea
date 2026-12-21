# Остановить бесконечный повтор поиска GraphQL-схем после ошибки

Тип — исправление ошибки. Нашли при статическом ревью `main`, приложение не запускали.

## Проблема

Цикл видно по коду. Почему `findFiles` падает на практике (проект ещё не зарегистрирован на бэкенде, оборвалось удалённое подключение), мы не воспроизводили.

1. Пользователь открывает файл `.graphql`. Монтируется `Toolbar`, его эффект видит `projects === null` и `discovering === false` и вызывает `discoverSchemasNow()` (`src/features/graphql/editor.tsx:90-92`).
2. `discoverSchemasNow` увеличивает `generation`, ставит `discovering: true` и делает четыре вызова `commands.findFiles(...)` (`src/features/graphql/store.ts:202-209`). Бэкенд отвечает ошибкой, например из `host.project(window)?` в `crates/ide-host/src/ops/nav.rs:107-110`.
3. Блок `catch` показывает уведомление «GraphQL schema discovery failed» без `key` (`src/features/graphql/store.ts:226-228`). Без ключа уведомления не схлопываются (`src/workbench/notificationStore.ts:204`). Блок `finally` ставит `discovering: false`, `projects` остаётся `null`.
4. Здесь расходится: у эффекта из шага 1 зависимости `[projects, discovering]`, `discovering` поменялся, и эффект снова видит «схем нет, поиск не идёт». Он запускает `discoverSchemasNow()` ещё раз, хотя ничего не изменилось.
5. Шаги 2–4 повторяются, пока вызов падает. Каждый круг — четыре IPC-вызова `findFiles` и ещё одно уведомление об ошибке. Если открыто окно GraphQL, у `SchemasView` такой же эффект (`src/features/graphql/GraphQLView.tsx:84-86`), и циклов становится два. Отменённый поиск (`isCancelled`) уведомление не показывает, но крутится так же.

Где именно проблема: состояние «поиск упал» не отличается от «поиск ещё не запускали», поэтому эффекты перезапускают его без конца.

## Что меняем

- Запоминаем в сторе, что поиск упал: например `discoveryError` или `failedAt`. Эффекты в `Toolbar` и `SchemasView` при такой отметке поиск не запускают.
- Повторяем поиск только по «Restart Schema Discovery», по файловой операции со схемой или конфигом либо с нарастающей задержкой.
- Даём уведомлению об ошибке постоянный `key` (`graphql-discovery`), чтобы повтор заменял прежнее уведомление, а не добавлял новое.

## Не меняется

- Успешный поиск, его результат и формат данных в сторе.
- Команда «Restart Schema Discovery» и реакция на изменения файлов схем и конфигов.
- Бэкенд-команда `find_files`.

## Критерий проверки

Vitest: мокаем `commands.findFiles`, чтобы он всегда отклонял промис, монтируем `Toolbar`, ждём несколько тиков. Проверяем, что `findFiles` вызван ограниченное число раз (сейчас растёт без предела) и что уведомление одно. Тест падает до фикса и проходит после. Время и нагрузку не измеряли.

## Открытые вопросы

- Нужен ли автоматический повтор с задержкой или хватит ручного «Restart Schema Discovery» и файловых событий?
- В каких реальных сценариях падает `findFiles`, мы не проверяли.

## Текст для GitHub issue

Title: GraphQL schema discovery retries endlessly and stacks error notifications when it fails

**Summary**

When GraphQL schema discovery fails, the editor toolbar (and the GraphQL tool window, if open) immediately starts it again. As long as the backend keeps failing, this repeats without limit: four `findFiles` IPC calls per round and one more "GraphQL schema discovery failed" notification each time. Found by static review of `main`; the loop follows from the code, but the real-world failure cause of `findFiles` was not reproduced.

**Mechanism**

1. A `.graphql` editor mounts. The toolbar effect sees `projects === null && !discovering` and calls `discoverSchemasNow()` (`src/features/graphql/editor.tsx:90-92`).
2. `discoverSchemasNow` sets `discovering: true` and calls `commands.findFiles` four times (`src/features/graphql/store.ts:202-209`). The call rejects, e.g. from `host.project(window)?` in `crates/ide-host/src/ops/nav.rs:107-110`.
3. `catch` shows an error notification without a `key`, so notifications are not deduplicated (`src/features/graphql/store.ts:226-228`, `src/workbench/notificationStore.ts:204`). `finally` sets `discovering: false`; `projects` stays `null`.
4. The effect depends on `[projects, discovering]`, so it runs again, sees the same "no schemas, not discovering" state and calls `discoverSchemasNow()` again.
5. Steps 2-4 repeat. `SchemasView` in the tool window has the same effect (`src/features/graphql/GraphQLView.tsx:84-86`) and adds a second loop. A cancelled discovery skips the notification but loops too.

**Expected vs actual**

- Expected: a failed discovery is reported once and retried only on an explicit restart, a relevant file change, or with backoff.
- Actual: discovery restarts immediately after each failure, indefinitely, and notifications pile up.

**Proposed fix**

- Record the failure in the store (`discoveryError` / `failedAt`) and have both effects skip auto-discovery while it is set.
- Retry only on "Restart Schema Discovery", on a schema/config file operation, or with backoff.
- Give the notification a stable `key` (`graphql-discovery`).

**How to verify**

A vitest with `commands.findFiles` mocked to reject, mounting `Toolbar`: assert `findFiles` is called a bounded number of times (today it grows without bound) and at most one notification is shown. Not measured at runtime.

## Решение

- Решение: берём с поправкой; в этот change сливаем review-feat-b-graphql-stale-project-schemas и пункт 1 (GraphQL) из review-feat-b-minor-fixes
- Приоритет: P1, сложность M
- Что поправить в proposal перед apply: оба эффекта повторяют поиск после перехода `discovering` в `false` при `projects === null`, каждый запуск делает четыре `findFiles`, уведомления без ключа копятся (история ограничена 200). Ввести общее состояние поиска с различием «не начинали, выполняется, ошибка» и общий Promise для текущего проекта; добавить ключ уведомления; разрешить явный restart и повтор после релевантной файловой операции (сейчас `index.ts:53` отбрасывает их после первой ошибки). Обработать отмену без немедленного перезапуска. Автоматический бесконечный retry, даже с задержкой, не делаем. Из слитых пунктов: при `resetGraphQL()` инвалидировать поколение и текущий Promise и сверять корень перед публикацией (учесть последовательность A, B, A, обработать устаревшие `catch` и `finally`); `ensureDiscovered():233–236` должен ждать текущий поиск, иначе первый вызов покажет ложный `noEndpoint()`. HTTP-часть (`runQuery()`, `introspectEndpoint()` продолжают выполнение после ожидания) вынести отдельным пунктом сложности M: нужны отмена и проверка актуальности перед побочными эффектами.
- Порядок и зависимости: делаем одним согласованным change'ем в таком порядке: инвалидирование при reset, общий Promise, обработка ошибки и эффекты. Параллельная правка `src/features/graphql/store.ts` небезопасна. Общие: `discoverSchemasNow`, `ensureDiscovered`, `generation`, `resetGraphQL`. С review-ui-balloon-fade-queue можно параллельно, если GraphQL меняет только вызывающую сторону; ключ уведомления использует существующий механизм дедупликации `notificationStore.ts`.
- Не проверено: частота реальных отказов, интенсивность цикла и зависание окна.
