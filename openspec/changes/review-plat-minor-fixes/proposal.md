# Платформенный слой (src/platform): девять мелких находок статического ревью

Тип — исправления (баги, стабильность, перф). Нашли статическим ревью снимка main, ничего не собирали и не запускали. Каждый пункт можно брать отдельным PR. Эти пункты не дублируют `review-core-minor-fixes` и `review-core-remote-channel-leak`, но пункты 6 и 7 соседствуют с ними, см. «Решение».

## Проблема

1. Слушатель событий бэкенда не пробуется заново, если первый `listen` упал.
   1. Первый `onIdeEvent` или `ideEventsReady()` вызывает `ensureListening`. Тот кладёт в `unlisten` промис от `getCurrentWebviewWindow().listen(...)` (`src/platform/ipc.ts:101-105`).
   2. `listen` отклоняется: окно ещё не готово на раннем старте или отказ по разрешениям.
   3. Здесь расходится: `unlisten` остаётся отклонённым промисом, `ensureListening` на любом следующем вызове видит его непустым и выходит. Все подписчики `onIdeEvent` молчат до конца жизни окна, `ideEventsReady()` отклоняется на каждый вызов, первое отклонение не обработано.

   Где именно проблема: отказ `listen` не сбрасывает `unlisten`.

2. Компоненты с `useContextKeys()` без селектора перерисовываются на каждое изменение любого ключа контекста.
   1. Любой `setContext` заменяет объект стора (`src/platform/context.ts:17-19`). Вызовов `setContext` много (грепом около 400 строк вне тестов), среди них ключи, которые меняются при каждом переносе фокуса и переключении вкладки (`editorTextFocus`, `editorPath`, `popupOpen`, `toolWindow.*.active`).
   2. Пять компонентов подписаны на весь объект: `src/ui/Menu.tsx:205`, `src/features/plugins/views/editorLayout.tsx:78`, `src/features/vcs/CommitView.tsx:1999`, `src/features/vcs/BranchWidget.tsx:443`, `src/workbench/ContributedToolbar.tsx:18`.
   3. Здесь расходится: они перерисовываются от каждого переключения, даже когда нужные им ключи не менялись. `BranchWidget` при этом пересчитывает `useMemo` по карте действий и контексту целиком.

   Где именно проблема: подписка на весь стор вместо нужных ключей. Профиль не снимали, цену перерисовок не знаем.

3. Кэш источников библиотек растёт без предела, и каждый ответ перерисовывает все хуки.
   1. Каждый завершённый запрос `requestLibrarySourceOrigin` делает `byPath: { ...s.byPath, [path]: value }` и `version + 1` (`src/platform/libraryOrigin.ts:167-170`). Объект копируется целиком и растёт с каждым открытым файлом библиотеки. Чистится только при смене проекта и при `languageServer ready` для декомпилированных записей.
   2. `useLibrarySourceOrigin` подписан на `s.version` и держит его в зависимостях эффекта (`libraryOrigin.ts:232-240`). Здесь расходится: ответ по любому пути перерисовывает и заново запускает эффект у каждого смонтированного хука.
   3. Ошибка запроса в кэш не попадает (`.catch(() => null)`, `libraryOrigin.ts:173`). `materializedLibraryContainer` зовёт запрос на каждый вызов, пока запись `undefined` (`libraryOrigin.ts:224-232`). При устойчивой ошибке это один IPC на каждую отрисовку строки.

   Где именно проблема: общий счётчик `version` в селекторах и отсутствие кэша для ошибок и предела размера.

4. `dirname()` пути Windows прямо под корнем диска возвращает диск без слеша.
   1. UI-пути разделены `/`, например `C:/p` (`src/platform/project.ts:178-184`). Регулярка распознаёт диск, `lastIndexOf("/")` даёт 2.
   2. Проверка `i <= 0` ложна, и результат `path.slice(0, 2)` равен `C:`. Здесь расходится: родитель `C:/p` должен быть `C:/`.
   3. `relativeDir(root, path)` сравнивает `dir === root` (`project.ts:166-170`). При корне `C:/` равенства нет, и вызывающий получает `relativePath("C:/", "C:")`, то есть `C:` вместо пустой строки.

   Где именно проблема: для пути с диском `dirname` отрезает слеш после `C:`.

5. После `closeProject()` в `useProject` остаются настройки закрытого проекта.
   1. `closeProject` вызывает бэкенд и ставит `{ project: null, lightEdit: false }` (`src/platform/project.ts:149-152`).
   2. Здесь расходится: `settings` (с слоем проекта) и `lightEditCarriedUntitled` не сбрасываются.
   3. `src/workbenchBoot.ts:16` читает настройки только когда `settings` пуст, поэтому экран приветствия и код, который читает `workflowSettings()`, `inspectionSettings()`, `scopes`, видит оверрайды закрытого проекта до открытия следующего. Приходит ли в этот момент `SettingsChanged` и перечитывает ли его `features/settings/runtime.ts`, не проверяли.

   Где именно проблема: `closeProject` не сбрасывает связанное с проектом состояние.

6. `reconnectRemote` на мгновение завершает удалённую сессию через собственный подписчик.
   1. `reconnectRemote` после `connectOrReplace` ставит `useProject.setState({ project: null })` (`src/platform/remote.ts:418`). `opening` в этом пути не выставлялся, он `false`.
   2. Подписчик в конце файла (`remote.ts:663-674`) видит `prev.project.root === session.root`, `s.opening === false` и `s.project?.root !== session.root`, и синхронно зовёт `disableRemote()`: маршрутизация сбрасывается, `useRemote` становится `{ session: null, lost: null, reconnecting: false }`.
   3. Здесь расходится: следующей же строкой `attachRemote` вызывает `enableRemote` (`remote.ts:269`). Подписчики `useRemote` видят конец сессии и сразу новую. Например, `syncRemoteResourcesSession` в `src/features/remote-dev/resources.ts:108-119` на `session: null` сбрасывает состояние мониторинга ресурсов, хотя хост тот же.

   Где именно проблема: подписчик на проект не знает, что идёт переподключение той же сессии. Флаг `attachingRemote` ставится только внутри `attachRemote`, уже после сброса проекта.

   Отличие от отчёта: сценарий «`attachRemote` упал до `enableRemote`, баннер потерян» не подтвердился, `enableRemote` вызывается синхронно первым действием.

7. Веб-мост перестаёт переподключаться, если сокет закрылся до `ready` без события `error`.
   1. После обрыва планируется `connect(false)`. Переменная `settled` локальна в каждом вызове `connect` и стартует `false` (`src/platform/webBridge.ts:399`).
   2. Новый сокет открылся и закрылся до сообщения `ready`, например сервер перезапускается посреди рукопожатия, и `error` не пришёл.
   3. Здесь расходится: обработчик `close` идёт по ветке `!settled`, отклоняет начальный промис (для переподключения он ничего не ждёт) и выходит, не планируя следующую попытку (`webBridge.ts:507-512`). Статус остаётся `reconnecting`, страница больше не пробует. Помогает только ручной перезахват сессии или перезагрузка.

   Где именно проблема: ветка `!settled` не различает первое подключение и переподключение.

8. Настройки TODO читаются из `localStorage` без проверки формы.
   1. `loadSettings` делает `{ ...DEFAULT_TODO_SETTINGS, ...JSON.parse(raw) }` (`src/platform/todo.ts:179-186`).
   2. Сохранённое значение `patterns: null` или строка (старая сборка, другое окно записало частичный патч, правка руками) попадает в стор.
   3. Здесь расходится: `activePatterns` вызывает `.filter` (`todo.ts:55`) и бросает, поэтому окно TODO и подсветка в редакторе падают на каждом сканировании. `syncTodoSettingsFromStorage` применяет такой же непроверенный разбор на каждое событие `storage` из других окон (`todo.ts:203`).

   Где именно проблема: разбор сохранённого значения не проверяет типы полей.

9. Подписи мышиных сочетаний частично не идут через каталог текстов.
   1. `formatBinding` строит подпись клика (`src/platform/keymap.ts:518-525`). `Wheel Up`, `Wheel Down` и `Middle Click` обёрнуты в `tx`.
   2. Здесь расходится: `"Left Click"` и запасной вариант `` `${key} Click` `` (для `Button4` и других) обычные строки, поэтому в zh они остаются английскими. `textCatalog.test.ts` их не видит, потому что строки присвоены переменной до использования.

   Где именно проблема: две ветки подписи не обёрнуты в `tx`, что противоречит правилу проекта про каталог текстов.

## Что меняем

1. `ensureListening`: на отказ сбрасываем `unlisten = null` и пишем ошибку через `logError`; следующий `onIdeEvent` пробует снова. Ошибку первой попытки обрабатываем.
2. Подписываем пять компонентов на нужные ключи (селектор с `useShallow`) или на заранее посчитанный результат `when`.
3. В `libraryOrigin`: Map с верхним пределом (LRU), убираем `version` из селекторов (достаточно записи по пути), ошибки кэшируем на короткий срок.
4. `dirname` для пути с диском оставляет слеш (`i === 2` даёт `path.slice(0, 3)`), для UNC останавливается на `//server/share`.
5. `closeProject` сбрасывает `settings` (или перечитывает через `commands.settingsGet()`) и `lightEditCarriedUntitled`.
6. Подписчик на проект учитывает переподключение: либо `reconnectRemote` не обнуляет проект до замены, либо ставим флаг «переподключаемся», который подписчик уважает (`attachingRemote` для этого пока не годится, он ставится позже).
7. В `close`: если это не первое подключение, всегда планируем следующую попытку независимо от `settled`.
8. `loadSettings` проверяет массивы и булевы значения, на каждом поле откатывается к значению по умолчанию.
9. Оборачиваем обе подписи в `tx` и добавляем ключи в `en.json` и `zh.json`.

## Не меняется

- Что именно приходит в IPC-событиях и их порядок.
- Грамматика when-условий (баг про плохое `when` вынесен в отдельный change `review-plat-bad-when-clause-throws`).
- Поведение первого подключения веб-моста: оно в `review-core-minor-fixes`, пункт 2.
- Освобождение каналов в `remoteInvoke`: это `review-core-remote-channel-leak`.

## Критерий проверки

Ничего из этого не запускали.

1. Юнит-тест: `listen` мокаем так, что один раз отклоняется, потом выполняется; события после второго вызова доходят.
2. React Profiler на переключении вкладок и фокуса с открытым виджетом веток Git; сравнить число рендеров до и после. Не измеряли.
3. Открыть 200 классов библиотеки, посмотреть число рендеров полосы вкладок и размер `byPath`. Не измеряли.
4. Юнит-тест `dirname("C:/a.txt") === "C:/"` и `relativeDir("C:/", "C:/a.txt") === ""`.
5. Открыть проект с оверрайдом проектного слоя, закрыть, прочитать `useProject.getState().settings`.
6. Юнит-тест со шпионом на `useRemote.subscribe` через `reconnectRemote`: сессия не должна становиться `null`.
7. Тест с фальшивым WebSocket, который закрывается сразу после открытия на втором `connect`: ждём следующую попытку.
8. `localStorage["openidea.todo.v1"] = '{"patterns":null}'`, открыть окно TODO.
9. Язык zh, Settings, Keymap, привязка `Button1` или `Button4`: подпись переведена.

## Открытые вопросы

- Пункт 2: насколько дорогие эти перерисовки на деле, не знаем. Без профиля это гипотеза, не берём в работу без цифр.
- Пункт 3: нужен ли LRU, или хватит убрать `version`; не проверяли, сколько записей набирается у реальных пользователей.
- Пункт 5: нужно ли сбрасывать настройки или достаточно перечитать; зависит от того, что сейчас ожидает экран приветствия (не смотрели).
- Пункт 6: влияние на монитор ресурсов вывели из кода, в окне не воспроизводили.
- Пункт 7: ждём ли мы `error` перед `close` на разных браузерах, не проверяли; в браузерах ошибка рукопожатия обычно даёт `error`, а закрытие сервером после открытия нет.
- Мелкие наблюдения, которые не стали пунктами и не проверяли: кэш `when`-выражений без предела (`context.ts:67`); `registerExtensionBindings` при снятии второй регистрации того же действия не возвращает первую; `noteDiagnosticCodes` пишет всю карту в `localStorage` из каждого окна (последний выигрывает); `refresh` в `windowGroups.ts` без нумерации ответов; `dispatch` в `ipc.ts` итерирует `Set` обработчиков «вживую».

## Решение

Берём все пункты, оценки наши.

- Пункт 1: P2, S.
- Пункт 2: P3, S; сначала профиль.
- Пункт 3: P3, M.
- Пункт 4: P2, S.
- Пункт 5: P2, S.
- Пункт 6: P2, M; соседствует с `review-feat-a-remote-reconnect-single-flight` (тот же `reconnectRemote` в `src/platform/remote.ts`), делать после него или вместе.
- Пункт 7: P2, S; тот же обработчик `close`, что в `review-core-minor-fixes` (пункт 2): другой сценарий (переподключение), но правку нужно согласовать, чтобы не конфликтовать.
- Пункт 8: P3, S.
- Пункт 9: P3, S; `en.json` и `zh.json` общие с любыми другими change, которые добавляют строки.

Общие файлы: `src/platform/remote.ts`, `src/platform/webBridge.ts`, `src/platform/keymap.ts`.

## Текст для GitHub issue

Ниже по одному блоку на пункт; блоки можно подавать отдельными issue.

### 1

Title: IDE event listener is never retried if the first `listen` rejects

**Summary.** `ensureListening` stores the `listen` promise in `unlisten` and returns early whenever it is set. If the first `listen` rejects, nothing resets it. Confirmed by reading; not reproduced.

**Mechanism.**

1. First `onIdeEvent` / `ideEventsReady()` calls `ensureListening` (`src/platform/ipc.ts:101-105`).
2. `getCurrentWebviewWindow().listen` rejects (early boot, permission error).
3. `unlisten` stays a rejected promise, so later calls return immediately.

**Expected vs actual.** Expected: the next subscription retries. Actual: all `onIdeEvent` handlers stay silent for the window's life, `ideEventsReady()` rejects every time.

**Proposed fix.** On rejection set `unlisten = null` and `logError`; retry on the next call.

**How to verify.** Unit test with `listen` mocked to reject once, then resolve. Not run.

### 2

Title: Components subscribed to the whole context-key store re-render on every key change

**Summary.** Five components call `useContextKeys()` without a selector. Suspected cost; no profile taken, not measured.

**Mechanism.**

1. `setContext` replaces the store object on any change (`src/platform/context.ts:17-19`); keys such as `editorTextFocus` and `popupOpen` flip on focus moves and tab switches.
2. `src/ui/Menu.tsx:205`, `src/features/plugins/views/editorLayout.tsx:78`, `src/features/vcs/CommitView.tsx:1999`, `src/features/vcs/BranchWidget.tsx:443`, `src/workbench/ContributedToolbar.tsx:18` subscribe to the whole object.
3. `BranchWidget` also recomputes a `useMemo` over the whole action map and context.

**Expected vs actual.** Expected: re-render only when a key the component reads changes. Actual (suspected): re-render on every change.

**Proposed fix.** Select the needed keys with `useShallow`, or a derived `when` result.

**How to verify.** React Profiler on tab switches and focus moves with the Git branch widget mounted, before and after. Not measured.

### 3

Title: Library source-origin cache is unbounded, and every lookup re-renders all hook users

**Summary.** Suspected perf and IPC overhead in `src/platform/libraryOrigin.ts`; not measured.

**Mechanism.**

1. Each finished lookup copies `byPath` and bumps `version` (`libraryOrigin.ts:167-170`); the object grows with every library file viewed.
2. `useLibrarySourceOrigin` selects `s.version` and lists it in effect deps (`libraryOrigin.ts:232-240`), so a lookup for any path re-runs every mounted hook.
3. Failed lookups are not cached (`.catch(() => null)`, `:173`), and `materializedLibraryContainer` re-requests while the entry is `undefined` (`:224-232`): one IPC per render under a persistent error.

**Proposed fix.** Map with an LRU cap, select the path entry only, cache failures briefly.

**How to verify.** Open 200 library classes and compare render counts of the tab strip and `byPath` size. Not measured.

### 4

Title: `dirname("C:/p")` returns `C:` instead of `C:/`

**Summary.** Confirmed by reading `src/platform/project.ts:178-184`; not run.

**Mechanism.**

1. Path `C:/p` matches the Windows regexp; `lastIndexOf("/")` is 2.
2. `i <= 0` is false, so the result is `path.slice(0, 2)`, i.e. `C:`.
3. `relativeDir("C:/", "C:/p")` compares `dir === root` (`project.ts:166-170`), fails, and returns `relativePath("C:/", "C:")`, a non-empty bogus directory.

**Expected vs actual.** Expected `C:/` and an empty relative dir; actual `C:`.

**Proposed fix.** Keep the slash for drive paths (`i === 2` returns `path.slice(0, 3)`); stop UNC at `//server/share`.

**How to verify.** Unit test `dirname("C:/a.txt") === "C:/"`. Not run; not tested on Windows.

### 5

Title: Closing a project leaves its effective settings in `useProject`

**Summary.** Suspected; whether a `SettingsChanged` event refreshes them on close was not checked.

**Mechanism.**

1. `closeProject` sets `{ project: null, lightEdit: false }` (`src/platform/project.ts:149-152`).
2. `settings` and `lightEditCarriedUntitled` keep their old values.
3. `src/workbenchBoot.ts:16` loads settings only when `settings` is null, so the welcome screen sees the closed project's overrides.

**Proposed fix.** Clear `settings` (or re-read with `settingsGet`) and `lightEditCarriedUntitled`.

**How to verify.** Open a project with a project-layer override, close it, read `useProject.getState().settings`. Not reproduced.

### 6

Title: `reconnectRemote` ends and restarts the remote session through its own project subscriber

**Summary.** Suspected from code; not reproduced in the app.

**Mechanism.**

1. `reconnectRemote` sets `useProject.setState({ project: null })` (`src/platform/remote.ts:418`) with `opening` false.
2. The subscriber at `remote.ts:663-674` sees the project root leave the session root and calls `disableRemote()`, so `useRemote` becomes `session: null`.
3. `attachRemote` immediately calls `enableRemote` (`remote.ts:269`). Subscribers such as `syncRemoteResourcesSession` (`src/features/remote-dev/resources.ts:108-119`) see session end, then a new session on the same host and reset their state.

**Proposed fix.** Keep the old project until `attachRemote` replaces it, or set a guard before clearing the project that the subscriber honours.

**How to verify.** Unit test with a `useRemote.subscribe` spy through `reconnectRemote`. Not run.

### 7

Title: Web bridge stops reconnecting when a reconnect socket closes before `ready` without an `error` event

**Summary.** Suspected; not reproduced. Related to, but not the same as, the first-connection failure in the web bridge.

**Mechanism.**

1. After a drop, `connect(false)` is scheduled; `settled` is local and starts false (`src/platform/webBridge.ts:399`).
2. The new socket opens, then closes before `ready` with no preceding `error`.
3. The `close` handler takes the `!settled` branch, rejects the initial promise and returns without scheduling another attempt (`webBridge.ts:507-512`). Status stays `reconnecting` forever.

**Proposed fix.** For `!isInitial`, always schedule the next attempt.

**How to verify.** Test with a fake WebSocket that closes right after open on the second `connect`. Not run.

### 8

Title: TODO settings read from `localStorage` are not validated

**Summary.** Confirmed by reading `src/platform/todo.ts:179-186`; not run.

**Mechanism.**

1. `loadSettings` spreads `JSON.parse(raw)` over the defaults with no shape check.
2. A stored `patterns: null` (older build, partial patch from another window, manual edit) reaches the store.
3. `activePatterns` calls `.filter` (`todo.ts:55`) and throws on every scan; `syncTodoSettingsFromStorage` re-applies the same parse on each `storage` event (`todo.ts:203`).

**Proposed fix.** Validate arrays and booleans and fall back per field.

**How to verify.** Set `localStorage["openidea.todo.v1"] = '{"patterns":null}'` and open the TODO view. Not run.

### 9

Title: "Left Click" and "<key> Click" shortcut labels bypass the text catalog

**Summary.** Confirmed by reading `src/platform/keymap.ts:518-525`; not run in zh.

**Mechanism.**

1. `formatBinding` wraps `Wheel Up`, `Wheel Down`, `Middle Click` in `tx`.
2. `"Left Click"` and `` `${key} Click` `` are plain strings, and `textCatalog.test.ts` does not see them.

**Expected vs actual.** Expected: translated in zh. Actual: English.

**Proposed fix.** Wrap both in `tx` and add the keys to `en.json` and `zh.json`.

**How to verify.** Set the language to zh, open Settings > Keymap with a `Button1` or `Button4` binding; run `textCatalog.test.ts`. Not run.
