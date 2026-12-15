# Мелкие находки ревью ядра и IPC

Тип — пакет мелких исправлений производительности и одного бага веб-режима. Нашли при статическом ревью снимка main. Ничего не собирали, не запускали и не измеряли. Каждый пункт можно отправить отдельным issue и чинить отдельным PR.

## Проблема

1. Каждое событие `Diagnostics` глубоко копируется несколько раз, а список окон пересобирается на каждое событие.
   1. Языковой сервер публикует диагностику файла с N элементами. `RecordingSink` копирует путь и `items` в `DiagnosticsStore` (`crates/ide-host/src/diagnostics_store.rs:60-66`), это первая копия.
   2. `ProjectViews` клонирует событие для каждого окна, кроме последнего (`crates/ide-host/src/views.rs:71-78`).
   3. `coalescing_sink` каждого окна кладёт в карту ожидания `event.clone()`, хотя `event` принадлежит ему и сразу после этого выбрасывается (`src-tauri/src/events.rs:95-111`). Это вторая копия даже для одного окна.
   4. Когда срабатывает таймер, `TauriSink::emit` для каждого события любого типа зовёт `document_windows` (`src-tauri/src/events.rs:218-237`, `src-tauri/src/windows.rs:932-937`): `app.webview_windows()` копирует всю карту окон, и каждая метка разбирается заново.
   5. Здесь расходится: на большом файле с тысячами диагностик во время набора это лишние выделения и копии на горячем пути событий, плюс копия карты окон на каждое событие (прогресс задач, FsChanged, отладка и т. д.).
2. Веб-режим: если первое подключение не удалось, страница остаётся пустой, а переподключения продолжаются в фоне.
   1. Браузер открывает `openidea-server --web`, пока сервер ещё стартует или после короткого сбоя сети.
   2. Сокет шлёт `error`. Обработчик ставит `settled = true` и отклоняет начальный промис (`src/platform/webBridge.ts:523-529`). `await initWebRuntime()` на верхнем уровне `src/main.tsx:5` бросает исключение, и загрузка дальше не идёт.
   3. Следом сокет шлёт `close`. Раз `settled` уже `true`, обработчик считает это потерей живой сессии, ставит `status: "reconnecting"` и планирует `connect(false)` с задержкой (`webBridge.ts:495-521`).
   4. Здесь расходится: переподключение может потом пройти, но приложение так и не загрузилось, пользователь видит пустую страницу и должен перезагрузить её сам. То же после начального таймаута в 15 секунд (`webBridge.ts:404-412`): `socket.close()` приводит к тому же `close` с `settled = true`.
3. Веб-сервер сжимает статику gzip на каждый запрос, в async-обработчике, без кэша.
   1. Браузер грузит веб-IDE и запрашивает бандлы JS и CSS.
   2. `serve_static_file` (`crates/ide-host/src/web_server/mod.rs:1165-1206`) читает файл и синхронно зовёт `gzip_bytes` (`mod.rs:1158-1163`, `Compression::fast()`) прямо на потоке tokio. Так же устроен `serve_index_html` (`mod.rs:1226-1252`).
   3. Здесь расходится: сжатие многомегабайтных бандлов занимает CPU на воркере, а воркеров в `--web` от 2 до 8 (`crates/ide-host/src/bin/server.rs:228-234`). На это время задерживается IPC по WebSocket у других вкладок. Результат не кэшируется, так что каждая новая вкладка без кэша браузера платит заново. Сколько миллисекунд это стоит на реальных бандлах, не измеряли.
4. Диспетчер горячих клавиш на каждое нажатие в редакторе несколько раз проходит по всем привязкам и создаёт строку на каждую.
   1. Пользователь печатает в редакторе CodeMirror. `isPlainTextField` возвращает `false` внутри `.cm-editor` (`src/platform/keymap.ts:726-730`), поэтому каждое `keydown` доходит до поиска привязок.
   2. Для обычного символа вроде `a` вне аккорда диспетчер делает `bindings.some(...)` по всем привязкам (`keymap.ts:1106`), затем `bindings.filter(...)` (`keymap.ts:1110`) и, если точного совпадения нет, ещё один `some` (`keymap.ts:1169`). Внутри аккорда добавляются ещё один-два прохода (`keymap.ts:1093-1097`). Каждый предикат создаёт строку `seq + " "`.
   3. Здесь расходится: на самом горячем пути ввода, для клавиш без привязки, это тысячи выделений строк и сравнений. На одно нажатие немного, но с автоповтором это нагрузка на GC. Сколько привязок в пресетах IntelliJ, точно не считали.

Где именно проблемы: лишние копии на пути диагностики; веб-загрузка не различает «не подключились в первый раз» и «потеряли связь»; сжатие статики на воркере без кэша; линейный поиск привязок вместо индекса.

## Что меняем

1. Копии диагностики:
   - в `coalescing_sink` держим `event` в `Option` и забираем его через `take()`, клонируем только в редком цикле переполнения `MAX_PENDING_DIAGNOSTICS`;
   - в `DiagnosticsStore` храним `Arc<[Diagnostic]>` или переносим вектор, а событию отдаём общую копию;
   - кэшируем список окон с документами по владельцу в `WindowsState` и обновляем его при создании и уничтожении окна.
2. Веб-загрузка: различаем неудачное первое подключение и потерю живой сессии. При неудаче первого подключения либо повторяем именно его, показывая экран «подключаемся…», и резолвим промис по `ready`, либо не планируем переподключения и показываем экран ошибки с кнопкой Retry. Новые строки — через каталог текстов (`en.json`, `zh.json`).
3. Статика: сжимаем на этапе сборки (`.gz` или `.br` рядом с файлом) и отдаём готовое, либо кэшируем сжатые байты в памяти по `(path, mtime)`. Минимум — `gzip_bytes` в `spawn_blocking`.
4. Привязки: в `cachedBindings` (`keymap.ts:283-308`) строим ещё `exact: Map<string, string[]>` и `prefixes: Set<string>` (все собственные префиксы аккордов). Диспетчер делает `exact.get(seq)` и `prefixes.has(seq)`.

## Не меняется

- Порядок и содержимое событий; какие окна их получают.
- Поведение веб-режима после успешной загрузки: переподключение живой сессии остаётся как есть.
- Заголовки ответов статики (`Cache-Control`, `Vary`, `Content-Encoding`).
- Результат диспетчера: какое действие запускается на какую клавишу, порядок приоритетов привязок.

## Критерий проверки

1. `diagnostics_coalescing_benchmark` в `src-tauri/src/events.rs` (запуск с `--ignored --nocapture`) до и после, плюс вариант с 1000 элементами диагностики на файл. Не измеряли.
2. Vitest с фейковым `WebSocket`, который один раз падает, а потом подключается: `initWebRuntime()` резолвится (или показан экран ошибки), а после отклонения не остаётся таймера переподключения.
3. Время `serve_static_file` для самого большого бандла (criterion или строка в логе) до и после; задержка ping/pong по открытому WebSocket, пока грузится вторая вкладка. Не измеряли.
4. Микробенчмарк в `pnpm perf` (10 тысяч обычных нажатий в элемент редактора) до и после; существующие тесты keymap проходят. Не измеряли.

## Открытые вопросы

- Пункт 2 меняет то, что видит пользователь веб-режима при неудачной загрузке. Нужен ли экран с Retry или достаточно бесконечного повтора с индикатором — решает мейнтейнер.
- Пункт 3: если сжимать при сборке, нужно решить, кто это делает (`pnpm build` или упаковка `openidea-server`).

## Текст для GitHub issue

### 1

Title: Each Diagnostics event is deep-cloned several times, and the document-window list is rebuilt per event

**Summary**

On the hot event path, a `Diagnostics` event with N items is copied at least twice even for a single window, and every event of any kind sent to a window clones the whole webview map to find document windows. Clones confirmed in code; cost not measured.

**Mechanism**

1. `RecordingSink` copies the path and `items` into `DiagnosticsStore` (`crates/ide-host/src/diagnostics_store.rs:60-66`).
2. `ProjectViews` clones the event for every window but the last (`crates/ide-host/src/views.rs:71-78`).
3. `coalescing_sink` inserts `event.clone()` into its pending map although it owns `event` and drops it right after (`src-tauri/src/events.rs:95-111`).
4. On flush, `TauriSink::emit` calls `document_windows` for every event (`src-tauri/src/events.rs:218-237`), which clones `app.webview_windows()` and re-parses every label (`src-tauri/src/windows.rs:932-937`).

**Expected vs actual**

- Expected: one owned copy moves through the pipeline; window lookup is cached.
- Actual: extra deep copies per event and a window-map clone per event.

**Proposed fix**

- `coalescing_sink`: keep `event` in an `Option` and `take()` it; clone only in the `MAX_PENDING_DIAGNOSTICS` overflow loop.
- Store `Arc<[Diagnostic]>` in `DiagnosticsStore`, or move the vector and share it with the event.
- Cache document windows per owner in `WindowsState`, updated on window create/destroy.

**How to verify**

- Run the ignored `diagnostics_coalescing_benchmark` in `src-tauri/src/events.rs` before/after, plus a variant with 1000 items per file. Not measured yet.

### 2

Title: Web mode: a failed first connection leaves a blank page while reconnect attempts keep running

**Summary**

If the first WebSocket connection fails (server still starting, short network blip, 15 s timeout), `initWebRuntime()` rejects and boot stops, leaving a blank page. The socket's following `close` event is treated as a lost live session and starts a background reconnect loop that can later succeed, but the app is never booted. Confirmed by code; not reproduced in a browser.

**Mechanism**

1. `src/main.tsx:5` runs `await initWebRuntime()` at module top level.
2. On `error`, the handler sets `settled = true` and rejects the initial promise (`src/platform/webBridge.ts:523-529`); boot stops.
3. The following `close` sees `settled === true`, sets `status: "reconnecting"` and schedules `connect(false)` with backoff (`webBridge.ts:495-521`).
4. The initial 15 s timeout (`webBridge.ts:404-412`) calls `socket.close()` after setting `settled`, which leads to the same reconnect loop.

**Expected vs actual**

- Expected: the user sees either a "connecting…" state that boots the app once the server is ready, or an error screen with Retry; no background loop after a rejected boot.
- Actual: a blank page and a background reconnect loop.

**Proposed fix**

- Distinguish "initial connect failed" from "live connection lost". On initial failure, retry the initial connect itself with a visible connecting screen and resolve on `ready`, or show an error screen with Retry and don't schedule reconnects.

**How to verify**

- Vitest with a fake `WebSocket` that errors once and then succeeds: `initWebRuntime()` resolves (or the error UI is shown), and no reconnect timer remains after a rejection.

### 3

Title: Web server gzips static assets on every request on an async worker, without a cache

**Summary**

`serve_static_file` and `serve_index_html` compress each compressible asset synchronously inside the async handler, on a tokio worker, on every request. The `--web` runtime has 2–8 workers, so a cold load of the multi-MB bundles can delay WebSocket IPC of other tabs. Confirmed by code; bundle sizes and timings not measured.

**Mechanism**

1. A browser loads the web IDE and requests the JS/CSS bundles.
2. `serve_static_file` (`crates/ide-host/src/web_server/mod.rs:1165-1206`) reads the file and calls `gzip_bytes` (`mod.rs:1158-1163`, `Compression::fast()`) inline; `serve_index_html` (`mod.rs:1226-1252`) does the same.
3. The runtime has 2–8 worker threads (`crates/ide-host/src/bin/server.rs:228-234`); CPU-bound compression there stalls other connections' tasks.
4. Nothing is cached, so each tab without a browser cache pays again (`assets/` are `immutable`, which only helps repeat visits in the same browser).

**Expected vs actual**

- Expected: static assets are compressed once (build time or in-memory cache) or at least off the async workers.
- Actual: compressed per request on a worker.

**Proposed fix**

- Precompress at build time (`.gz`/`.br` next to each asset) and serve those, or cache compressed bytes keyed by `(path, mtime)`.
- At minimum, run `gzip_bytes` in `spawn_blocking`.

**How to verify**

- Time `serve_static_file` for the largest bundle before/after; measure WebSocket ping/pong latency on an open tab while a second tab loads. Not measured yet.

### 4

Title: Keymap dispatcher scans every binding several times per keystroke in the editor

**Summary**

Every keydown in the CodeMirror editor reaches the keymap dispatcher, which does linear `some`/`filter` passes over all effective bindings and allocates `seq + " "` per element, even for plain characters with no binding. Confirmed by code; cost not measured.

**Mechanism**

1. `isPlainTextField` returns false inside `.cm-editor` (`src/platform/keymap.ts:726-730`), so editor keystrokes reach binding lookup.
2. Outside a chord, a plain key runs `bindings.some(...)` (`keymap.ts:1106`), `bindings.filter(...)` (`keymap.ts:1110`) and, with no exact match, another `bindings.some(...)` (`keymap.ts:1169`). Inside a chord there are one or two more passes (`keymap.ts:1093-1097`). Each predicate builds a new `seq + " "` string.
3. `cachedBindings` (`keymap.ts:283-308`) already caches the flat pair list but no index.

**Expected vs actual**

- Expected: O(1) lookups per keystroke.
- Actual: several linear scans with per-element string allocation on the hottest input path.

**Proposed fix**

- In `cachedBindings`, also build `exact: Map<string, string[]>` and `prefixes: Set<string>` (every proper prefix of each chord); the dispatcher uses `exact.get(seq)` and `prefixes.has(seq)`.

**How to verify**

- A `pnpm perf` micro-benchmark (10k plain keystrokes into an editor element) before/after; existing keymap tests still pass. Not measured yet.

## Решение

- Решение: берём с поправкой. Пакет делим на четыре изменения, при apply отдельные PR по пунктам.
- Приоритет: P2, сложность M суммарно
- Что поправить в proposal перед apply: основания менять сразу диагностику и управление окнами нет, разделить по правилу "одна проблема на PR".
- Порядок и зависимости: пункт про диагностику живёт в `review-core-remote-diagnostics-coalescing` (одна функция `coalescing_sink` и её тесты, параллельно не редактировать). Веб-загрузка, gzip и keymap независимые, PR раздельные, работать можно параллельно. Gzip делит файл `crates/ide-host/src/web_server/mod.rs` с веб-диагностикой. Оптимизации принимать по результатам измерений.
- Не проверено: реальная нагрузка GC, задержки WebSocket, выигрыш оптимизаций.

Пункты:

- 1. Диагностика (лишняя копия события): сливаем с `review-core-remote-diagnostics-coalescing`, P2 / S. Убрать лишний `event.clone()` в очереди. `document_windows` вызывается не для всех событий. `Arc` только в хранилище не устранит копирование `Vec<Diagnostic>` из события.
- 2. Веб-загрузка (`src/platform/webBridge.ts`, `src/main.tsx`): ждёт мейнтейнера, P2 / S, принятое решение ниже. `error` или таймаут отклоняет начальный промис, потом `close` запускает бесполезное переподключение, `close` до `ready` без `error` обрабатывается иначе. Отказ редкий, но срывает запуск веб-IDE.
- 3. Gzip (`web_server/mod.rs`): берём с поправкой, P2 / S. Сжатие идёт на воркере для подходящих ответов, статика уже кэшируется по HTTP. Начать с `spawn_blocking`.
- 4. Keymap (`src/platform/keymap.ts`): берём с поправкой, P2 / S. Линейные проходы подтверждены, но `filter` не создаёт строку префикса. При индексации нельзя применять мутирующий `reverse()` к массиву из кэша.

### Принятое решение

- Вариант для веб-загрузки: ограниченные повторы начального handshake, затем экран ошибки с Retry (вариант 3 у Codex). Повторять с `requestedProject`, прекращать попытки при `superseded`. Новые строки добавлять в `en.json` и `zh.json`, кнопка доступна с клавиатуры.
- Почему: восстановление после краткого сбоя и понятный выход при постоянном. Бесконечные повторы дают вечное ожидание, один Retry без автоповтора оставляет лишнее действие пользователю.
- Мейнтейнеру подтвердить: это меняет поведение запуска веб-IDE, нужен label `needs-decision`. Число повторов и интервал в Codex не обоснованы, выбрать при apply.
