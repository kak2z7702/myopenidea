# Мелкие исправления во фронтенд-фичах (GraphQL, Plots, плагины, Python Packages)

Тип — пакет мелких исправлений с низкой важностью. Нашли при статическом ревью `main`, приложение не запускали, ничего не замеряли. Каждый пункт можно оформить отдельным issue и отдельным PR.

## Проблема

1. Параллельные GraphQL-действия запускают повторный поиск схем, и первый вызов сообщает «No GraphQL endpoint» (подтверждено по коду).
   1. Сразу после открытия проекта (`projects === null`) пользователь запускает «Execute GraphQL». `runQuery` вызывает `ensureDiscovered()` (`src/features/graphql/store.ts:359`), та запускает поиск с `run = 1` (`store.ts:233-236`).
   2. До его окончания кто-то ещё вызывает `ensureDiscovered()` или `discoverSchemasNow()`: эффект тулбара, второй Execute, «Open Configuration File». Стартует поиск 2, `generation` становится 2.
   3. Здесь расходится: поиск 1 заканчивается и выходит раньше времени (`run !== generation`, `store.ts:223`), не записав `projects`. `ensureDiscovered()` первого вызова возвращается, а `projects` всё ещё `null`.
   4. `runQuery` идёт дальше: `endpointFor` возвращает `null`, и `noEndpoint()` показывает «No GraphQL endpoint ... Declare one under extensions.endpoints» (`store.ts:360-361`) для проекта, где эндпоинт объявлен. Каждый наложившийся поиск ещё и повторяет 4 вызова `findFiles(…, 10000)` и до 500 чтений файлов.

   Где именно проблема: `ensureDiscovered()` не ждёт уже идущий поиск, а запускает свой.

2. Plots держит полноразмерный data URL для каждой из 100 миниатюр и грузит их все сразу (подозрение, память не измеряли).
   1. Скрипт рисует много графиков, `plotAdded` добавляет до `MAX_PLOTS = 100` путей (`src/features/plots/store.ts:10`).
   2. Все `Thumbnail` монтируются разом, без виртуализации и без `IntersectionObserver`. Каждый вызывает `fsReadImage(path)`, получает весь PNG как base64 data URL и держит строку в состоянии (`src/features/plots/PlotsView.tsx:14-37`).
   3. Здесь расходится: каждый `<img>` декодирует полноразмерную картинку, чтобы нарисовать миниатюру. При 100 больших графиках это 100 base64-строк и 100 декодированных битмапов, пока окно открыто, а при открытии окна — 100 одновременных IPC-чтений.

   Где именно проблема: миниатюры грузятся все сразу и в полном размере.

3. Навигация плагинов раз в секунду запрашивает полный список файлов, пока проект индексируется (подтверждено по коду).
   1. Открывается проект с плагином, у которого есть `documentIndexers`, начинается индексация.
   2. `runDiscovery` вызывает `pluginNavigationFiles()`, получает все подходящие пути и `indexing: true`, поэтому `discovered` остаётся `false` (`src/features/plugins/navigation.ts:187-203`).
   3. Здесь расходится: в `finally` условие `!discovered && ready()` ставит повтор через 1 с (`navigation.ts:208`). Весь список путей идёт по IPC каждую секунду до конца индексации и каждый раз фильтруется через `known.has`.
   4. При этом обработчик `indexState` (`navigation.ts:322-324`) уже вызывает `discover()`, когда индексация заканчивается, так что опрос нужен только на случай ошибки. Таймер нигде не сохраняется, и `reset()` не может его снять.

   Где именно проблема: повтор раз в секунду срабатывает и при обычной индексации, а не только после ошибки.

4. Python Packages теряет идущую pip-операцию, когда окно размонтируется (подозрение: не проверяли, размонтируется ли окно при скрытии).
   1. Пользователь нажимает Install. `run()` создаёт канал, кладёт `job` в состояние компонента через `setJob(...)` и вызывает `sdkPythonPip` (`src/features/python-packages/PackagesView.tsx:244-285`).
   2. Пользователь скрывает или закрывает окно Python Packages, компонент размонтируется. Процесс pip на бэкенде продолжает работать.
   3. Здесь расходится: при повторном открытии `job` равен `null`. UI не показывает прогресс и даёт запустить вторую pip-операцию на том же интерпретаторе. Параллельные pip на одном окружении могут его испортить. `finally` первой операции (`local.reload()`) срабатывает на размонтированном экземпляре.

   Где именно проблема: состояние операции живёт в компоненте, а не в сторе.

5. Plots импортирует другую фичу напрямую (`@/features/viewers/ImageViewer`, `src/features/plots/PlotsView.tsx:10`) — нарушение правила «фичи не импортируют друг друга». Это часть общей проблемы, см. `review-feat-a-cross-feature-imports`; здесь отдельно не чиним.

## Что меняем

1. GraphQL: храним промис идущего поиска (`let inflight: Promise<void> | null`). `ensureDiscovered()` ждёт его, а `discoverSchemasNow()` возвращает существующий промис, если не нужен принудительный перезапуск.
2. Plots: грузим миниатюры лениво, когда они становятся видимы; просим у бэкенда уменьшенную копию или используем `decoding="async"` и `createImageBitmap` с ограничением размера; освобождаем `src` у миниатюр далеко за пределами видимой области.
3. Навигация плагинов: пока `inventory.indexing`, полагаемся на событие `indexState`; повтор через секунду оставляем только при `discoveryFailed`, с нарастающей задержкой; таймер сохраняем и снимаем в `reset()`.
4. Python Packages: переносим `job`, `log` и `jobError` в модульный zustand-стор с ключом по интерпретатору, как в `python-console/store.ts`. `run()` по-прежнему отказывает, пока для интерпретатора идёт операция.
5. Cross-feature import — в `review-feat-a-cross-feature-imports`.

## Не меняется

- Внешнее поведение фич: те же действия, тексты, порядок графиков, команды pip.
- IPC-контракты, кроме случая, если для Plots решим добавить команду уменьшенной миниатюры (тогда `pnpm gen:bindings`).

## Критерий проверки

1. Vitest с отложенным `findFiles`: параллельно вызываем `runQuery` и `discoverSchemasNow`, проверяем, что уведомления «No GraphQL endpoint» нет, а `findFiles` вызван 4 раза, а не 8.
2. Снимок кучи со 100 графиками до и после. Не измеряли.
3. Число вызовов `plugin_navigation_files` через IPC-монитор Tauri MCP во время индексации большого фикстура. Не измеряли. Юнит-тест: при `indexing: true` повтор через 1 с не ставится.
4. Vitest или e2e: запускаем операцию (мок, который не резолвится), размонтируем и снова монтируем окно, проверяем, что видна кнопка Cancel, а Install выключен.
5. См. `review-feat-a-cross-feature-imports`.

## Открытые вопросы

- Пункт 2: нужна ли бэкенд-команда для уменьшенных миниатюр или хватит ленивой загрузки? Реальную память не мерили.
- Пункт 4: размонтируется ли окно Python Packages при скрытии, мы не проверяли. Если нет, пункт сводится к закрытию окна и смене проекта.

## Текст для GitHub issue

### 1

Title: GraphQL: concurrent actions start duplicate schema discoveries and the first caller reports "No GraphQL endpoint"

**Summary**

`ensureDiscovered()` starts a new discovery instead of awaiting one in flight. When two callers overlap, the first discovery is discarded by the generation check and its caller proceeds with `projects === null`, showing "No GraphQL endpoint" for a project that declares one. Found by static review of `main`; confirmed from code, not reproduced in the app.

**Mechanism**

1. Right after a project opens, "Execute GraphQL" calls `runQuery`, which calls `ensureDiscovered()` (`src/features/graphql/store.ts:359`, `store.ts:233-236`), starting discovery `run = 1`.
2. Before it finishes, the toolbar effect, a second Execute or "Open Configuration File" starts discovery 2 (`generation = 2`).
3. Discovery 1 returns early at `run !== generation` (`store.ts:223`) without setting `projects`; the first `ensureDiscovered()` resolves with `projects` still `null`.
4. `endpointFor` returns `null` and `noEndpoint()` fires (`store.ts:360-361`). Each overlapping discovery also repeats 4 `findFiles(…, 10000)` calls and up to 500 file reads.

**Expected vs actual**

- Expected: concurrent callers share one discovery and see its result.
- Actual: a false "No GraphQL endpoint" notification and duplicated work.

**Proposed fix**

Keep the in-flight discovery promise; `ensureDiscovered()` awaits it, and `discoverSchemasNow()` returns it unless a restart is forced.

**How to verify**

Vitest with a deferred `findFiles`: run `runQuery` and `discoverSchemasNow` concurrently, assert no "No GraphQL endpoint" notification and 4 `findFiles` calls instead of 8.

### 2

Title: Plots: all thumbnails load full-resolution data URLs at once

**Summary**

The Plots tool window mounts up to 100 thumbnails at once; each reads the whole PNG as a base64 data URL via `fsReadImage` and keeps it in state, and each `<img>` decodes the full-size bitmap. Found by static review of `main`; memory impact is suspected, not measured.

**Mechanism**

1. A script draws many figures; up to `MAX_PLOTS = 100` are kept (`src/features/plots/store.ts:10`).
2. Every `Thumbnail` calls `fsReadImage(path)` on mount and stores the data URL (`src/features/plots/PlotsView.tsx:14-37`); no virtualisation or `IntersectionObserver`.
3. 100 large figures mean 100 base64 strings plus 100 decoded bitmaps while the window is open, and 100 concurrent IPC reads when it opens.

**Expected vs actual**

- Expected: thumbnails load lazily and at thumbnail size.
- Actual: everything loads eagerly at full resolution.

**Proposed fix**

Load thumbnails when visible; request a downscaled thumbnail from the backend (or use `decoding="async"` and a size-limited `createImageBitmap`); release `src` for thumbnails far out of view.

**How to verify**

Heap snapshot with 100 plots before/after. Not measured yet.

### 3

Title: Plugin navigation polls the full file inventory every second while the project indexes

**Summary**

While indexing is in progress, plugin navigation discovery re-requests the full path list every second, although an `indexState` handler already triggers discovery when indexing ends. Found by static review of `main`; confirmed from code, call counts not measured.

**Mechanism**

1. A project with a `documentIndexers` plugin opens and starts indexing.
2. `runDiscovery` calls `pluginNavigationFiles()`, gets every eligible path and `indexing: true`, so `discovered` stays false (`src/features/plugins/navigation.ts:187-203`).
3. `finally` schedules `discover()` again in 1 s when `!discovered && ready()` (`navigation.ts:208`); the full path list crosses IPC every second and is filtered against `known`.
4. `onIdeEvent("indexState", ...)` (`navigation.ts:322-324`) already calls `discover()` when indexing ends. The timer is not stored, so `reset()` cannot clear it.

**Expected vs actual**

- Expected: during indexing, wait for the `indexState` event; poll only after failures.
- Actual: full inventory transfer every second until indexing finishes.

**Proposed fix**

While `inventory.indexing`, rely on `indexState`; keep the retry only for `discoveryFailed`, with exponential backoff; track the timer and clear it in `reset()`.

**How to verify**

Count `plugin_navigation_files` calls with the Tauri MCP IPC monitor while a large fixture indexes (not measured); unit test that no 1 s retry is scheduled when `indexing: true`.

### 4

Title: Python Packages loses track of a running pip job when the tool window unmounts

**Summary**

The pip job state (`job`, `log`, `jobError`) lives in `PackagesView` component state. If the view unmounts while pip runs, reopening it shows no progress and allows a second concurrent pip run on the same interpreter. Found by static review of `main`; whether the tool window unmounts on hide was not checked (suspected).

**Mechanism**

1. Install calls `run()`, which sets `job` in component state and calls `sdkPythonPip` (`src/features/python-packages/PackagesView.tsx:244-285`).
2. The view unmounts; the backend pip process keeps running.
3. On reopen, `job` is `null`: no progress, Install enabled, a second pip run can start on the same environment. The first job's `finally` (`local.reload()`) runs against the unmounted instance.

**Expected vs actual**

- Expected: a running pip job stays visible and blocks another job on the same interpreter.
- Actual: the job is forgotten by the UI.

**Proposed fix**

Move `job`, `log` and `jobError` into a module-level zustand store keyed by interpreter (as `python-console/store.ts` does); `run()` keeps refusing while a job for that interpreter exists.

**How to verify**

Vitest or e2e: start a job with a never-resolving mock, unmount and remount the view, assert Cancel is shown and Install is disabled.

### 5

Plots importing `@/features/viewers/ImageViewer` (`src/features/plots/PlotsView.tsx:10`) is covered by the cross-feature imports issue (`review-feat-a-cross-feature-imports`); no separate issue.

## Решение

- Решение: берём с поправкой, пакет делим; два пункта переносим
- Приоритет: P2, сложность M (по пунктам ниже)
- Что поправить в proposal перед apply: при apply разбить на отдельные PR по пунктам. Пункты:
  - 1. GraphQL (P2, S): переносим в review-feat-b-graphql-discovery-retry-loop. `ensureDiscovered():233–236` не ждёт текущий поиск, первый вызов может завершиться до публикации второго и показать ложный `noEndpoint()`; общий Promise должен учитывать принудительный restart и смену проекта. Лимит 500 касается схем, конфиги читаются дополнительно.
  - 2. Plots (P2, S): берём с поправкой. Все `Thumbnail` запрашивают полный data URL (до 100 графиков), `ide-vfs/src/bytes.rs:170–188` читает весь файл до 64 МиБ. Начать с загрузки по видимости и освобождения невидимых изображений. Сто одновременных запросов при обычном накоплении не доказаны: `plotAdded` сам показывает окно. Делать после вынесения `ImageViewer` (см. следующий пункт).
  - 3. Plugin navigation (P1, S): берём с поправкой. `navigation.ts:187–208` повторяет запрос через секунду после завершения предыдущего, бэкенд возвращает до 20 тыс. путей. Сохранять таймер, отменять при reset, применять задержку при ошибках, обязательно запоминать `indexState(false)`, пришедший во время активного Promise, иначе финальный проход потеряется.
  - 4. Python Packages (P2, M): берём с поправкой. `PackagesView.tsx:244–285` хранит задачу локально; обычное скрытие компонент сохраняет, сценарий размонтирования даёт перенос между областями. Хранить задачу по интерпретатору (новый `src/features/python-packages/store.ts`), обновлять список у текущего подписчика после завершения.
  - 5. Cross-feature import (P3, S): переносим в review-feat-a-cross-feature-imports. `PlotsView.tsx:10` напрямую импортирует `@/features/viewers/ImageViewer`; повторный рефакторинг здесь не нужен.
- Порядок и зависимости: пункты 2, 3, 4 независимы между собой. Пункт 2 после выноса `ImageViewer` в review-feat-a-cross-feature-imports. Пункт 3 лежит в одной фиче с review-feat-b-plugin-output-full-replace, но в других файлах. Пункт 4: жизненный цикл процессов установки проверять отдельно от review-run-minor-fixes. Пункт 1 идёт в одном change'е с GraphQL (общий `store.ts`, параллельно не править).
- Не проверено: потребление памяти декодированными изображениями, частота IPC, воспроизведение параллельного pip, повреждение окружения.

## Итог

Дата: 2026-12-22. Код сверяли с upstream/main 87f5a2882, ничего не запускали.

Вердикт: живых пунктов нет.

- Пункт 1 (GraphQL, параллельные поиски): исправлено, PR #11466, коммит f6399372c. `ensureDiscovered` ждёт идущий поиск.
- Пункт 2 (миниатюры Plots): не стоит делать. Код прежний (`src/features/plots/PlotsView.tsx`), но графики накапливаются по одному, предел — 100, и заметной нагрузки никто не показал: память не мерили.
- Пункт 3 (навигация плагинов): исправлено, PR #11460, коммит 7314470c9.
- Пункт 4 (задача pip в состоянии компонента): не стоит делать. Код прежний (`PackagesView.tsx:244-284`), но скрытое окно остаётся смонтированным, и прогресс теряется только при переносе окна в другую область во время установки. Перенос состояния в стор — объём M.
- Пункт 5 (импорт `ImageViewer`): ведём в `review-feat-a-cross-feature-imports`.
