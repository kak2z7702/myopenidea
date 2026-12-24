# Не публиковать GraphQL-схемы старого проекта после переключения проекта

Тип — исправление ошибки. Нашли при статическом ревью `main`, приложение не запускали.

## Проблема

Гонку видно по коду, вручную мы её не воспроизводили.

1. В проекте A что-то запускает `discoverSchemasNow()`: «Execute GraphQL» через `ensureDiscovered()`, файловая операция со схемой (`src/features/graphql/index.ts:52-55`) или тулбар редактора. Функция запоминает `root = A` и `run = ++generation`, допустим 1, и ждёт `findFiles` и чтение файлов (`src/features/graphql/store.ts:202-222`).
2. Пользователь открывает проект B в том же окне. Подписка на `useProject` вызывает `resetGraphQL()` (`src/features/graphql/index.ts:48-50`). Та возвращает стор в `INITIAL` (`projects: null`, `discovering: false`) и убирает опубликованные диагностики (`src/features/graphql/store.ts:91-94`), но `generation` не трогает.
3. Если в этот момент открыто окно GraphQL или GraphQL-редактор, их эффект видит пустой стор и запускает поиск для B, `generation` становится 2, и результат A потом отбрасывается. Если ни окна, ни редактора нет, новый поиск никто не запускает, `generation` остаётся 1.
4. Здесь расходится: поиск A завершается, проверка `run !== generation` (`store.ts:223`) проходит, потому что 1 равно 1. Вызывается `setProjects(discoverSchemas(A, ...))` (`store.ts:224`). Стор проекта B получает схемы и эндпоинты A, а `publishSchemaDiagnostics` (`store.ts:102`) пишет диагностики неразрешённых типов по путям A в общий стор диагностик.
5. `projects` больше не `null`, поэтому ни тулбар, ни окно поиск для B не запускают. B показывает схемы A, пока пользователь не нажмёт «Restart Schema Discovery». Тулбар запуска может предложить эндпоинты A, если пути файлов B попадают под устаревший `p.root`.

Где именно проблема: `resetGraphQL()` сбрасывает стор, но не отменяет поиск, который уже идёт, а `discoverSchemasNow` перед записью не сверяет корень с текущим проектом.

## Что меняем

- `resetGraphQL()` увеличивает `generation`, чтобы все поиски, начатые до сброса, отбрасывали результат.
- Перед `setProjects` сверяем `root` с `useProject.getState().project?.root` как вторую защиту.
- Так же при сбросе очищаем `running` и отменяем запрос `httpExecute`, который ещё идёт.

## Не меняется

- Алгоритм поиска схем и формат `SchemaProject`.
- Поведение внутри одного проекта, «Restart Schema Discovery», реакция на файловые события.

## Критерий проверки

Vitest: мокаем `findFiles` отложенным промисом, вызываем `discoverSchemasNow()`, затем `resetGraphQL()`, затем резолвим мок. Проверяем, что `useGraphQL.getState().projects` остаётся `null` и диагностики A не опубликованы. До фикса тест падает.

## Открытые вопросы

- `findFiles` и `fsReadText` берут проект окна на бэкенде в момент вызова. Если переключение случилось между вызовами, поиск может смешать файлы B с корнем A. Мы это не проверяли, фикс с `generation` закрывает и этот случай.
- Как отменять `httpExecute` при сбросе — через `cancelRequest` или достаточно забыть результат, решаем при реализации.

## Текст для GitHub issue

Title: GraphQL: switching projects during schema discovery publishes the previous project's schemas and diagnostics

**Summary**

`resetGraphQL()` resets the store when the project root changes, but it does not invalidate a discovery already in flight. If nothing starts a new discovery for the new project before the old one finishes, the old project's schemas, endpoints and unresolved-type diagnostics end up in the new project's store. Found by static review of `main`; not reproduced manually.

**Mechanism**

1. In project A, `discoverSchemasNow()` runs (from "Execute GraphQL" via `ensureDiscovered()`, a schema file operation in `src/features/graphql/index.ts:52-55`, or an editor toolbar). It captures `root = A` and `run = ++generation` (say 1) and awaits `findFiles` and file reads (`src/features/graphql/store.ts:202-222`).
2. The user opens project B in the same window. The `useProject` subscription calls `resetGraphQL()` (`src/features/graphql/index.ts:48-50`), which restores `INITIAL` and clears diagnostics (`src/features/graphql/store.ts:91-94`) but does not bump `generation`.
3. If the GraphQL tool window or a GraphQL editor is mounted, its effect starts a discovery for B and the stale result is dropped. If not, `generation` stays 1.
4. Discovery 1 resolves; `run !== generation` is false (`store.ts:223`), so `setProjects(discoverSchemas(A, ...))` runs (`store.ts:224`). B's store now holds A's schemas and endpoints, and `publishSchemaDiagnostics` (`store.ts:102`) publishes A's diagnostics.
5. `projects` is no longer `null`, so nothing rediscovers for B until "Restart Schema Discovery".

**Expected vs actual**

- Expected: results of a discovery started for project A are discarded once the project changes.
- Actual: they are applied to project B's state.

**Proposed fix**

- Bump `generation` in `resetGraphQL()`.
- Before `setProjects`, check that `root` still equals `useProject.getState().project?.root`.
- On reset, also clear `running` and cancel an in-flight `httpExecute`.

**How to verify**

A vitest with a deferred `findFiles` mock: start `discoverSchemasNow()`, call `resetGraphQL()`, resolve the mock, and assert `useGraphQL.getState().projects` stays `null`. Fails today. Not reproduced in the running app.

## Решение

- Решение: сливаем с review-feat-b-graphql-discovery-retry-loop (каталог остаётся, работа ведётся там)
- Приоритет: P2, сложность S (HTTP-часть отдельным пунктом M)
- Что поправить в proposal перед apply: `resetGraphQL():91–94` очищает состояние и диагностики, но оставляет `generation`, поэтому старый поиск проходит проверку `:223` и публикует результат через `setProjects`. При reset инвалидировать поколение и текущий Promise, сверять корень перед публикацией, обработать устаревшие `catch` и `finally`. Сравнения путей недостаточно при последовательности A, B, A. Для HTTP-части (`runQuery()`, `introspectEndpoint()`): отмена и проверка актуальности перед побочными эффектами; `running` уже очищается через `INITIAL`.
- Порядок и зависимости: параллельно с review-feat-b-graphql-discovery-retry-loop не делать, правим `src/features/graphql/{store.ts,index.ts}` одним change'ем.
- Не проверено: реальная гонка в интерфейсе, отправка запроса к чужому эндпоинту, запись в чужой проект. Риск низкий для discovery.

## Сверка 2026-12-22

Сверяли с upstream/main 87f5a2882 чтением кода, ничего не запускали. Из описанного осталась только HTTP-часть. Если этот раздел расходится с текстом выше, верен он.

- Поиск схем исправлен в PR #11466 (f6399372c): `resetGraphQL` поднимает `generation` и бросает `inflight`, `stillCurrent` сверяет корень (`src/features/graphql/store.ts:98-103, 210-213`). Шаги 1–5 выше больше не воспроизводятся.
- Осталась HTTP-часть: `runQuery` (`store.ts:394`) после ответа пишет `result` и открывает вкладку, не проверяя, что проект прежний. `resetGraphQL` сбрасывает `running`, но не отменяет `httpExecute`.
- Польза низкая: нужно сменить проект, пока идёт запрос. Потеря — чужой ответ в окне GraphQL нового проекта. Объём S: запомнить `generation` до запроса, сверить после, отменить `running` в `resetGraphQL`.

## Итог

Дата: 2026-12-22. Вердикт: основное исправлено, HTTP-часть не стоит делать.

- Публикация схем старого проекта: исправлено, PR #11466, коммит f6399372c.
- Ответ `runQuery` после смены проекта (`src/features/graphql/store.ts:394` в upstream/main 87f5a2882): код прежний. Не делаем: проект надо сменить, пока идёт запрос, а потеря — один чужой ответ в окне GraphQL.
