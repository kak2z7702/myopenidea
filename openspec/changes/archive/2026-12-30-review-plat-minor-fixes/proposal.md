# Платформенный слой (src/platform): мелкие находки статического ревью

Тип — исправления (баги, стабильность, перф). Нашли статическим ревью снимка main, ничего не собирали и не запускали. Каждый пункт можно брать отдельным PR.

## Проблема

### 4. `dirname()` пути Windows прямо под корнем диска возвращает диск без слеша

1. UI-пути разделены `/`, например `C:/p` (`src/platform/project.ts:196-202`). Регулярка распознаёт диск, `lastIndexOf("/")` даёт 2.
2. Проверка `i <= 0` ложна, и результат `path.slice(0, 2)` равен `C:`. Здесь расходится: родитель `C:/p` должен быть `C:/`.
3. `relativeDir(root, path)` сравнивает `dir === root` (`project.ts:182-186`). При корне `C:/` равенства нет, и вызывающий получает `relativePath("C:/", "C:")`, то есть `C:` вместо пустой строки.

Где именно проблема: для пути с диском `dirname` отрезает слеш после `C:`.

### 5. После `closeProject()` в `useProject` остаются настройки закрытого проекта

1. `closeProject` вызывает бэкенд и ставит `{ project: null, lightEdit: false }` (`src/platform/project.ts:165-168`).
2. Здесь расходится: `settings` (с слоем проекта) и `lightEditCarriedUntitled` не сбрасываются.
3. `src/workbenchBoot.ts:16` читает настройки только когда `settings` пуст, поэтому экран приветствия и код, который читает `workflowSettings()`, `inspectionSettings()`, `scopes`, видит оверрайды закрытого проекта до открытия следующего. `features/settings/runtime.ts:92` перечитывает настройки по событию `settingsChanged`, но в `begin_close` (`crates/ide-host/src/lib.rs:604`) отправки этого события мы не увидели, функцию прочитали не до конца.

Где именно проблема: `closeProject` не сбрасывает связанное с проектом состояние.

### 7. Веб-мост перестаёт переподключаться, если сокет закрылся до `ready` без события `error`

1. После обрыва планируется `connect(false)`. Переменная `settled` локальна в каждом вызове `connect` и стартует `false` (`src/platform/webBridge.ts:425`).
2. Новый сокет открылся и закрылся до сообщения `ready`, например сервер перезапускается посреди рукопожатия, и `error` не пришёл.
3. Здесь расходится: обработчик `close` идёт по ветке `!settled`, отклоняет начальный промис (для переподключения он ничего не ждёт) и выходит, не планируя следующую попытку (`webBridge.ts:533-538`). Статус остаётся `reconnecting`, страница больше не пробует. Помогает только ручной перезахват сессии или перезагрузка.

Где именно проблема: ветка `!settled` не различает первое подключение и переподключение.

### 9. Подписи мышиных сочетаний частично не идут через каталог текстов

1. `formatBinding` строит подпись клика (`src/platform/keymap.ts:533-537`). `Wheel Up`, `Wheel Down` и `Middle Click` обёрнуты в `tx`.
2. Здесь расходится: `"Left Click"` и запасной вариант `` `${key} Click` `` (для `Button4` и других) обычные строки, поэтому в zh они остаются английскими. `textCatalog.test.ts` их не видит, потому что строки присвоены переменной до использования.

Где именно проблема: две ветки подписи не обёрнуты в `tx`, что противоречит правилу проекта про каталог текстов.

## Что меняем

- Пункт 4: `dirname` для пути с диском оставляет слеш (`i === 2` даёт `path.slice(0, 3)`), для UNC останавливается на `//server/share`.
- Пункт 5: `closeProject` сбрасывает `settings` (или перечитывает через `commands.settingsGet()`) и `lightEditCarriedUntitled`.
- Пункт 7: В `close`: если это не первое подключение, всегда планируем следующую попытку независимо от `settled`.
- Пункт 9: Оборачиваем обе подписи в `tx` и добавляем ключи в `en.json` и `zh.json`.

## Не меняется

- Что именно приходит в IPC-событиях и их порядок.
- Грамматика when-условий (баг про плохое `when` вынесен в отдельный change `review-plat-bad-when-clause-throws`).
- Поведение первого подключения веб-моста: оно в `review-core-minor-fixes`, пункт 2.
- Освобождение каналов в `remoteInvoke`: это `review-core-remote-channel-leak`.

## Критерий проверки

Ничего из этого не запускали.

- Пункт 4: Юнит-тест `dirname("C:/a.txt") === "C:/"` и `relativeDir("C:/", "C:/a.txt") === ""`.
- Пункт 5: Открыть проект с оверрайдом проектного слоя, закрыть, прочитать `useProject.getState().settings`.
- Пункт 7: Тест с фальшивым WebSocket, который закрывается сразу после открытия на втором `connect`: ждём следующую попытку.
- Пункт 9: Язык zh, Settings, Keymap, привязка `Button1` или `Button4`: подпись переведена.

## Открытые вопросы

- Пункт 5: нужно ли сбрасывать настройки или достаточно перечитать; зависит от того, что сейчас ожидает экран приветствия (не смотрели).
- Пункт 7: ждём ли мы `error` перед `close` на разных браузерах, не проверяли; в браузерах ошибка рукопожатия обычно даёт `error`, а закрытие сервером после открытия нет.

## Снято при сверке 2026-12-22

Код сверяли с upstream/main 87f5a2882, ничего не запускали. Номера оставшихся пунктов прежние.

- Пункт 1 (`listen` падает и не пробуется заново): не стоит делать. Причины, по которой первый вызов отклонился бы, а следующий прошёл, мы не нашли: права окна заданы при сборке. Код прежний, `src/platform/ipc.ts:108-112`.
- Пункт 2 (`useContextKeys()` без селектора): не стоит делать. `Menu` и `BranchesPopup` живут, только пока открыты (`BranchWidget.tsx:435-445`), остальные подписчики небольшие. Замера, который показал бы цену, нет.
- Пункт 3 (кэш источников библиотек): не стоит делать. Запись появляется только для открытых и показанных файлов Java-библиотек, параллельные запросы склеивает `inFlight`, а ошибка не меняет стор и сама новую отрисовку не вызывает (`libraryOrigin.ts:157-184`).
- Пункт 6 (`reconnectRemote` на мгновение завершает сессию): не стоит делать. Между `project: null` и `enableRemote` нет ни одного `await` (`remote.ts:486-496`), а `enableRemote` всё равно публикует новый объект сессии. Потеря сводится к сбросу показаний монитора ресурсов и `irohLink` до следующего обновления.
- Пункт 8 (настройки TODO без проверки формы): не стоит делать. `updateTodoSettings` всегда пишет полный объект (`todo.ts:203-210`), `patterns: null` получается только ручной правкой `localStorage`.

## Решение

Берём оставшиеся пункты, оценки наши.

- Пункт 4: P2, S.
- Пункт 5: P2, S.
- Пункт 7: P2, S; тот же обработчик `close`, что в `review-core-minor-fixes` (пункт 2): другой сценарий (переподключение), но правку нужно согласовать, чтобы не конфликтовать.
- Пункт 9: P3, S; `en.json` и `zh.json` общие с любыми другими change, которые добавляют строки.

Файлы: `src/platform/project.ts` (4 и 5), `src/platform/webBridge.ts` (7), `src/platform/keymap.ts` (9).

## Текст для GitHub issue

Ниже по одному блоку на пункт; блоки можно подавать отдельными issue.

### 4

Title: `dirname("C:/p")` returns `C:` instead of `C:/`

**Summary.** Confirmed by reading `src/platform/project.ts:196-202`; not run.

**Mechanism.**

1. Path `C:/p` matches the Windows regexp; `lastIndexOf("/")` is 2.
2. `i <= 0` is false, so the result is `path.slice(0, 2)`, i.e. `C:`.
3. `relativeDir("C:/", "C:/p")` compares `dir === root` (`project.ts:182-186`), fails, and returns `relativePath("C:/", "C:")`, a non-empty bogus directory.

**Expected vs actual.** Expected `C:/` and an empty relative dir; actual `C:`.

**Proposed fix.** Keep the slash for drive paths (`i === 2` returns `path.slice(0, 3)`); stop UNC at `//server/share`.

**How to verify.** Unit test `dirname("C:/a.txt") === "C:/"`. Not run; not tested on Windows.

### 5

Title: Closing a project leaves its effective settings in `useProject`

**Summary.** Suspected; whether a `SettingsChanged` event refreshes them on close was not checked.

**Mechanism.**

1. `closeProject` sets `{ project: null, lightEdit: false }` (`src/platform/project.ts:165-168`).
2. `settings` and `lightEditCarriedUntitled` keep their old values.
3. `src/workbenchBoot.ts:16` loads settings only when `settings` is null, so the welcome screen sees the closed project's overrides.

**Proposed fix.** Clear `settings` (or re-read with `settingsGet`) and `lightEditCarriedUntitled`.

**How to verify.** Open a project with a project-layer override, close it, read `useProject.getState().settings`. Not reproduced.

### 7

Title: Web bridge stops reconnecting when a reconnect socket closes before `ready` without an `error` event

**Summary.** Suspected; not reproduced. Related to, but not the same as, the first-connection failure in the web bridge.

**Mechanism.**

1. After a drop, `connect(false)` is scheduled; `settled` is local and starts false (`src/platform/webBridge.ts:425`).
2. The new socket opens, then closes before `ready` with no preceding `error`.
3. The `close` handler takes the `!settled` branch, rejects the initial promise and returns without scheduling another attempt (`webBridge.ts:533-538`). Status stays `reconnecting` forever.

**Proposed fix.** For `!isInitial`, always schedule the next attempt.

**How to verify.** Test with a fake WebSocket that closes right after open on the second `connect`. Not run.

### 9

Title: "Left Click" and "<key> Click" shortcut labels bypass the text catalog

**Summary.** Confirmed by reading `src/platform/keymap.ts:533-537`; not run in zh.

**Mechanism.**

1. `formatBinding` wraps `Wheel Up`, `Wheel Down`, `Middle Click` in `tx`.
2. `"Left Click"` and `` `${key} Click` `` are plain strings, and `textCatalog.test.ts` does not see them.

**Expected vs actual.** Expected: translated in zh. Actual: English.

**Proposed fix.** Wrap both in `tx` and add the keys to `en.json` and `zh.json`.

**How to verify.** Set the language to zh, open Settings > Keymap with a `Button1` or `Button4` binding; run `textCatalog.test.ts`. Not run.
