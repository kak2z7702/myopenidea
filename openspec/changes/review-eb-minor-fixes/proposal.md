## Проблема

Пакет мелких находок из `src/editor` (navigation, refactor, structure, TextField). Все нашли статическим чтением, ничего не запускали и не измеряли. У каждого пункта свой короткий разбор и свой блок для issue; в PR можно брать пункты по одному или группой.

### 1. Change Signature, Pull/Push и Extract Interface шлют запрос, который уже отменён

1. Пользователь вызывает действие, `startX` (A) делает `running?.abort()`, создаёт свой контроллер и ждёт `whenSynced(view)`.
2. Пользователь вызывает действие ещё раз. Вызов B гасит контроллер A. У A слушателя `abort` ещё нет.
3. A просыпается, вешает слушатель на уже погашенный сигнал (он не сработает) и отправляет `lspSignatureInfo` или `lspHierarchyMembers`. Проблемный шаг: запрос не отменяется, результат отбрасывается только по `run.signal.aborted` после ответа.
4. Два запроса к серверу одновременно. На jdtls они дорогие.

Места: `refactor/signature.ts` (около 170-180), `refactor/hierarchy.ts` (около 112-121), `refactor/extractInterface.ts` (слушатель около строки 98). Где именно проблема: нет проверки `run.signal.aborted` после первого `await`.

### 2. Иконки рекурсии и лямбд перезапрашиваются при правке другого документа

1. `watchOtherFiles` (`navigation/recursionGutter.ts`, около 256-272) вызывает `stale()` на `docChanged` другого документа, `docPatched`, `workspaceEditApplied` и на `fsChanged` не из output.
2. `stale()` это `refreshSoon()` (`navigation/lspMarkerGutter.ts`, около 203): `generation++`, `memo` выбрасывается, текущий запрос отменяется, ставится новый проход.
3. При двух открытых Java-редакторах каждая правка в одном стирает `memo` второго. Проблемный шаг: через 500 мс все видимые вызовы и лямбды второго снова спрашиваются через `lspGotos` (по 60 позиций за запрос). Сохранение того же файла тоже стирает его собственный `memo`.

Где именно проблема: `memo` стирается целиком, хотя ответ мог не измениться.

### 3. Маркеры гаттера пересобираются на каждое нажатие клавиши

1. `StateField.update` (`navigation/lspMarkerGutter.ts` около 152-178 и `navigation/implementationGutter.ts` около 775-782) на `docChanged` возвращает новый массив через `value.map`.
2. Источник иконок ищет `RangeSet` в `WeakMap` по этому массиву. Проблемный шаг: на каждом нажатии промах, все маркеры снова группируются, создаются новые `GutterMarker` (`options.marker(...)`, `new InheritanceMarker`), потом гаттер сравнивает их через `eq`.
3. Работа O(число маркеров) на нажатие в основном потоке. На обычном файле мала, заметна на сотнях методов с иконками.

Где именно проблема: `RangeSet` строится заново вместо того, чтобы пройти через `tr.changes`.

### 4. Упавший провайдер навигации блокирует все следующие

1. `contributedNavigation` (`navigationProviders.ts`, около 62-70) идёт по `providers` по порядку с `await provider(view, offset)` без try/catch.
2. Если провайдер N бросает, цикл выходит с ошибкой. Проблемный шаг: провайдеры после N для этого offset не спрашиваются. Запись в `pending` удаляется, следующий hover снова спрашивает N, снова падение.
3. `pending` ключуется точным offset, поэтому мышь над словом спрашивает каждого провайдера по разу на каждый символ, пока попадание (`hits`) не накроет слово.

В `relatedItems` (`relatedProviders.ts`) падения провайдеров уже ловятся через `.catch`. Где именно проблема: нет обработки ошибки одного провайдера в цикле.

### 5. Next/Previous Method и Super Method используют каретку и outline до запроса

1. `caretOutline` (`navigation/index.ts`, около 57-70) ждёт синхронизации, читает каретку, потом ждёт `docOutline`.
2. За это время пользователь печатает. `gotoMethod` переводит позицию из старого outline через `posToOffset(view.state.doc, target)` уже по новому документу. Проблемный шаг: каретка попадает не туда, если правка выше неё, и `scrollIntoView` двигает окно.
3. В `superMethod` (около 104-142) `head` читается до четырёх `await`, а `caretAnchor(view, head)` после них. Вкладка за это время может закрыться, и `view` уничтожен. Если каретка сдвинулась, якорь попапа указывает не на ту позицию.

Другие потоки (`signature.ts`, `hierarchy.ts`) сверяют `view.state.doc !== state.doc`, эти нет. Где именно проблема: нет сравнения документа до и после запроса.

### 6. TextField сбрасывает каретку в конец, если значение отличается от текста редактора

1. Родитель получает `onChange(text)` и сохраняет значение, возможно преобразованное (обрезка, нормализация) или позже по времени.
2. Эффект по `[value]` (`TextField.tsx`, около 217-225) находит `doc.toString() !== value` и заменяет весь документ с `selection: { anchor: value.length }`.
3. Проблемный шаг: если состояние родителя отстаёт от второго нажатия, эффект перезапишет более новый текст старым значением и поставит каретку в конец. Это «прыгающая каретка».

Поправка к отчёту: эффект зависит только от `[value]`, а не запускается на каждый рендер, поэтому замечание про `doc.toString()` на каждом рендере неверно. Замена всего документа O(n) на расхождение остаётся. Обычный синхронный `setState` в React этого не вызывает, нужен родитель с задержкой или преобразованием значения. Где именно проблема: замена документа целиком и каретка в конец при любом расхождении.

### 7. withFallback с "slow" не отменяет запрос к серверу после победы fallback

1. При `when` с `"slow"` fallback стартует через `slowMs`, его ответ возвращается через `Promise.race` (`structure/index.ts`, около 173-186).
2. `fromLsp` продолжается, его никто не отменяет, `.catch(() => {})` прячет только ошибку. Проблемный шаг: медленный запрос остаётся в очереди сервера и заканчивается ни для кого.

Поправка к отчёту: в `src` не нашли вызовов, которые передавали бы `"slow"` в `when` (`grep` по `slow` и `slowMs` в `src/*.ts*`, кроме `phone/` и настроек, дал только само определение). Значит, сейчас путь, возможно, мёртвый, и находка латентная. Где именно проблема: у `lsp()` нет сигнала отмены.

## Что меняем

- Пункт 1: проверяем `run.signal.aborted` сразу после `await whenSynced(view)` и выходим, либо вешаем слушатель до первого `await`. Три файла.
- Пункт 2: не стираем `memo` целиком, а перезапрашиваем только ответы, которые могли измениться, либо поднимаем debounce для этих перезапусков. Способ выбираем при работе.
- Пункт 3: пропускаем `RangeSet` через `tr.changes`, перестраиваем только на `setMarkers`.
- Пункт 4: каждый провайдер в try/catch, при ошибке пропускаем; отмену пробрасываем при необходимости. Offset нормализовать к началу слова для ключа `pending` — по желанию.
- Пункт 5: запоминаем `view.state.doc` до запроса и выходим, если он изменился (или мапим цель через изменения); перед попапом проверяем `view.dom.isConnected`.
- Пункт 6: вычисляем минимальный diff старой и новой строки и диспатчим минимальную правку с сохранением выделения, либо пропускаем эффект, если значение равно последнему тексту из `onChange`.
- Пункт 7: если вызовы с `"slow"` появятся, добавляем `AbortSignal` в `lsp(signal)` и гасим его, когда победил fallback. Пока вызовов нет, решаем, нужен ли пункт вообще.

## Не меняется

- Результаты разметки, навигации и рефакторингов для пользователя, если отмены и сбоев не было.
- IPC-типы и `src/bindings.ts`.
- Кэш наследования и Python-граф: они в `review-eb-inheritance-cache-bump` и `review-eb-py-import-invalidate`.
- Диалог иерархии целиком: `review-eb-hierarchy-cancel-applies`.

## Критерий проверки

- Пункт 1: вызвать действие дважды подряд на большом файле, посчитать `lspSignatureInfo` и `lspHierarchyMembers` в IPC-мониторе (ожидаем 1). Не измеряли.
- Пункт 2: два Java-файла в разделённом виде, печатать в одном, смотреть `lspGotos` для другого. Не измеряли.
- Пункт 3: профиль набора текста в файле с около 500 методов с иконками наследования. Не измеряли.
- Пункт 4: тест с провайдером, который бросает, и вторым, который отвечает; ждём ответ второго. Тест падает до фикса.
- Пункт 5: нажать Next Method и быстро печатать на медленном сервере. Не проверяли.
- Пункт 6: родитель, который обрезает или задерживает `setState`, быстрый набор в поле сообщения коммита. Не проверяли.
- Пункт 7: найти вызовы с `"slow"`, посчитать запросы в полёте после ответа fallback. Не проверяли.

## Открытые вопросы

- Пункт 7: нужен ли он, если вызовов с `"slow"` нет? Не проверяли тесты и внешние пакеты на такой вызов.
- Пункт 2: как узнать, что ответ другого файла не мог повлиять на `memo` этого? Пока без проверки.
- Пункт 6: есть ли в проекте родитель `TextField`, который преобразует значение? Не искали.
- Брать пункты одним PR или отдельными: по правилам проекта «одна проблема на PR», предлагаем разбить по пунктам.

## Решение

- Берём пункты 1, 4, 5 как есть; 2, 3, 6 с оговоркой (на измерениях пока не основаны, делаем после замера или по запросу мейнтейнеров); 7 решаем после ответа на вопрос о вызовах. Оценка (помечено как оценка): все P3.
- Сложность (оценка): 1 S, 2 M, 3 M, 4 S, 5 S, 6 S, 7 S.
- Общие файлы с другими change: `refactor/hierarchy.ts` с `review-eb-hierarchy-cancel-applies`; `navigation/implementationGutter.ts` с `review-eb-inheritance-cache-bump` и `review-eb-py-import-invalidate`.

## Текст для GitHub issue

Ниже по блоку на каждый пункт. Все блоки основаны на статическом чтении кода, ни один не воспроизведён.

### Issue 1

Title: Change Signature / Pull-Push / Extract Interface send a request that was already superseded

Summary

When the action is triggered twice quickly, the first run registers its abort listener after the signal was already aborted, so its LSP request is sent and never cancelled. Not reproduced.

Steps / mechanism

1. Run A calls `running?.abort()`, creates its controller and awaits `whenSynced(view)` (`src/editor/refactor/signature.ts:~170-180`, `hierarchy.ts:~112-121`, `extractInterface.ts:~90-98`).
2. Run B aborts A's controller; A has no listener yet.
3. A resumes, adds the listener to an aborted signal (never fires) and sends `lspSignatureInfo` / `lspHierarchyMembers`. The result is dropped only after it returns.

Expected vs actual

- Expected: one LSP request.
- Actual: two requests; A's keeps the server busy (expensive with jdtls).

Proposed fix

Check `run.signal.aborted` right after `await whenSynced(view)` and return, or register the listener before the first await.

How to verify

Trigger the action twice in a row on a large file and count requests in the IPC monitor (expect 1). Not measured.

### Issue 2

Title: Recursion and lambda gutter icons are re-queried whenever another open document is edited

Summary

`watchOtherFiles` marks the gutter stale on every edit of another document, which clears the memo and re-asks all visible calls. Not reproduced or measured.

Steps / mechanism

1. `watchOtherFiles` (`src/editor/navigation/recursionGutter.ts:~256-272`) calls `stale()` on other documents' `docChanged`, `docPatched`, `workspaceEditApplied` and non-output `fsChanged`.
2. `stale()` is `refreshSoon()` (`navigation/lspMarkerGutter.ts:~203-209`): `generation++`, memo discarded, in-flight request cancelled, new pass scheduled.
3. With two Java editors open, each keystroke in one clears the memo of the other, which asks `lspGotos` again (60 positions per request) after 500 ms. Saving the same file also clears its own memo.

Expected vs actual

- Expected: only answers that can change are re-asked.
- Actual: the whole memo is dropped.

Proposed fix

Keep memo entries and re-ask only those whose answer can change, or use a longer debounce for watch-triggered refreshes.

How to verify

Split two Java files, type in one, watch `lspGotos` for the other. Not measured.

### Issue 3

Title: Gutter marker sets are rebuilt on every keystroke

Summary

The marker StateField returns a new array on each doc change, so the WeakMap lookup of the marker RangeSet always misses and all markers are grouped and created again. Not profiled.

Steps / mechanism

1. The field `update` maps markers with `value.map` on `docChanged` (`src/editor/navigation/lspMarkerGutter.ts:~152-178`, `implementationGutter.ts:~775-782`).
2. The icon-area source looks the RangeSet up in a WeakMap keyed by that array: always a miss, so it regroups markers and creates new `GutterMarker` objects each time.

Expected vs actual

- Expected: existing RangeSet mapped through `tr.changes`.
- Actual: O(markers) rebuild per keystroke; small for normal files, possibly visible with hundreds of markers.

Proposed fix

Map the RangeSet through `tr.changes` and rebuild only on `setMarkers`, or reuse the array when no marker moved.

How to verify

Profile typing in a file with about 500 methods with inheritance icons. Not measured.

### Issue 4

Title: A failing navigation provider blocks all providers after it

Summary

`contributedNavigation` awaits providers one by one without error handling; one rejecting provider hides all later providers for that offset. Reading confirms the missing handling; the user-visible effect depends on which providers are registered.

Steps / mechanism

1. `src/editor/navigationProviders.ts:~62-70` loops over `providers` with `await provider(view, offset)` and no try/catch.
2. If provider N rejects, providers after N are never asked; the pending entry is deleted, so the next hover repeats the failure.
3. `pending` is keyed by exact offset, so moving across a word asks every provider once per character offset until a hit covers the word.

Expected vs actual

- Expected: a failing provider is skipped, as `relatedItems` does with `.catch`.
- Actual: the loop exits with the error.

Proposed fix

Wrap each provider in try/catch and skip on error; optionally key `pending` by word start.

How to verify

Register a provider that throws plus a second one that answers; the second must answer. Test fails before the fix. Not run yet.

### Issue 5

Title: Next/Previous Method and Super Method use a caret and outline captured before the request

Summary

The caret and outline are read before awaits; after an edit the old position is applied to the new document. Suspected, not reproduced.

Steps / mechanism

1. `caretOutline` (`src/editor/navigation/index.ts:~57-70`) waits for sync, reads the caret, then awaits `docOutline`.
2. The user types; `gotoMethod` applies the old target with `posToOffset(view.state.doc, target)` to the new document and moves the caret and viewport.
3. `superMethod` (~104-142) reads `head` before four awaits and uses `caretAnchor(view, head)` after them; the view may be gone or the caret may have moved.

Expected vs actual

- Expected: the action is dropped, or the target is mapped, when the document changed (as `signature.ts` and `hierarchy.ts` do with `view.state.doc !== state.doc`).
- Actual: the caret can land in the wrong place.

Proposed fix

Remember `view.state.doc` before the request and return when it changed; check `view.dom.isConnected` before opening the popup.

How to verify

Press Next Method and type quickly on a slow server. Not run.

### Issue 6

Title: TextField replaces the whole document and moves the caret to the end when the controlled value differs

Summary

The value effect replaces the whole editor document and puts the caret at the end whenever `doc.toString() !== value`. If the parent transforms or delays the value, the caret jumps. Suspected, not reproduced.

Steps / mechanism

1. The user types; `onChange(text)` goes to the parent, which may store a transformed or delayed value.
2. The effect on `[value]` (`src/editor/TextField.tsx:~217-225`) finds a mismatch and replaces the full document with `selection: { anchor: value.length }`.
3. If the parent state lags behind a newer keystroke, newer text is overwritten and the caret goes to the end.

Expected vs actual

- Expected: minimal change, selection kept where possible.
- Actual: full replacement and caret at the end.

Proposed fix

Diff the old and new strings and dispatch a minimal change, or skip the effect when the value equals the last text passed to `onChange`.

How to verify

Use a parent that trims or delays `setState` and type fast in the Commit message field. Not run.

### Issue 7

Title: withFallback with "slow" leaves the language server request running after the fallback won

Summary

After the fallback answers, the LSP request keeps running and nothing cancels it. Latent: no caller in `src` passes `"slow"` as far as a search of `src/*.ts*` showed.

Steps / mechanism

1. With `when` containing `"slow"`, the fallback starts after `slowMs` and wins through `Promise.race` (`src/editor/structure/index.ts:~173-186`).
2. `fromLsp` continues; `.catch(() => {})` only hides its error. The slow request stays in the server queue.

Expected vs actual

- Expected: the request is cancelled when the fallback wins.
- Actual: it finishes later for nobody.

Proposed fix

Give `lsp` an optional `AbortSignal` and abort it when the fallback wins. Do this only if a caller using `"slow"` exists or is planned.

How to verify

Find callers with `when: [..., "slow"]` and count in-flight requests after the fallback answered. Not run.
