# Мелкие находки ревью src/editor (a-l): устаревший ответ проверок, лишняя работа на правку, текст ошибки

Пакет из семи мелких находок статического ревью `src/editor`. Код читали, ничего не собирали и не измеряли. Каждый пункт можно брать отдельным PR; в одну задачу их объединяет только то, что они мелкие.

## Проблема

Пункты ниже. В каждом: шаги, проблемный шаг словами, одна строка «где именно проблема».

### 1. Ответ проверки опечаток, синтаксиса и путей кладётся на более новый текст (13a-1)

1. Пользователь делает паузу. Через 500-800 мс плагин зовёт `run`, тот берёт `mine = ++seq`, ждёт `whenSynced` и отправляет запрос в бэкенд: `spellCheck`, `structure.syntaxErrors`, `webUnresolvedReferences` (`src/editor/lsp/spelling.ts:268-300`, `syntaxErrors.ts:109-125`, `fileReferences.ts:150-167`).
2. Пока запрос в пути, пользователь печатает дальше. `update` только ставит таймер заново, `seq` не трогает, поэтому проверка `mine !== seq` остаётся ложной.
3. Проблемный шаг: ответ приходит, его диапазоны относятся к тексту на момент запроса, а `rangeToOffsets` и `diagnosticsSync.anchor` (`src/editor/lsp/diagnostics.ts:263-271`) применяют их к текущему документу.
4. Подчёркивания и цели быстрого исправления опечатки сдвинуты на длину правки, пока не закончится следующая проверка. `typoAt` перед исправлением сверяет слово с текстом, так что порчи документа нет, но подчёркивание неверное.

Где именно проблема: ответ не привязан к версии документа, для которой считался.

Что меняем: запоминаем `view.state.doc` перед запросом и отбрасываем ответ, если документ другой (или двигаем диапазоны через изменения с тех пор); проще: увеличивать `seq` в `update` при `docChanged`.

### 2. Лишняя работа дорожки обзора и меток диагностик на правку и ход каретки (13a-5)

1. В файле тысячи диагностик (сгенерированный код, много предупреждений). На каждую хранится `ProblemMark`.
2. На каждую правку `marksField.update` создаёт N новых объектов (`src/editor/lsp/diagnostics.ts:217-228`), фасет `scrollbarMarks` заново собирает `values.flat()` (`src/editor/api.ts:472-474`), а замер дорожки вызывает `view.lineBlockAt` по два раза на метку (`src/editor/core/cm/lanes.ts:141-163`).
3. Проблемный шаг: ограничение `rows.size > MAX_RENDERED` считает разные строки дорожки, а не метки. Если метки схлопываются в немного строк, ограничение не срабатывает и обходятся все N.
4. Движение каретки (`selectionSet`, `lanes.ts:99-112`) запускает тот же полный проход ради одной чёрточки каретки.

Где именно проблема: стоимость пропорциональна числу меток, а не числу отрисованных строк.

Что меняем: отдельный замер для чёрточки каретки; пропускать проход по меткам на `selectionSet`; прерывать цикл по числу итераций; позиции меток мапить лениво.

### 3. Любое изменение объекта настроек переконфигурирует все открытые документы (13a-7)

1. Любая запись настроек (`saveToDictionary` в `src/editor/lsp/spelling.ts:84-91`, `setEditorSetting` в `src/editor/lsp/inlay.ts:37-40`) создаёт новый объект `useProject.settings`.
2. Контроллер сравнивает только ссылку (`src/editor/core/controller.ts:454-462`) и зовёт `manager.applySettings()` для всех документов, включая скрытые вкладки.
3. Проблемный шаг: каждый документ отправляет переконфигурирование с восемью заново построенными расширениями (отступы, перенос, sticky, шрифт, комментарии, сворачивание, каретка, режим без отвлечений) и `appearanceEffects`, независимо от того, менялась ли часть настроек редактора (`src/editor/core/model/document.ts:677-710`, `:1316-1318`).
4. При десятках вкладок это десятки полных переконфигураций на запись, не относящуюся к редактору.

Где именно проблема: сравнение по ссылке на весь объект вместо нужной части.

Что меняем: сравнивать срез настроек, который читает `applySettings` (`settings.editor`, файлы, ключи отступов), либо пропускать документы, у которых входы эффектов не изменились.

### 4. Tab и Shift-Tab между аргументами превращают весь документ в строку (13a-8)

1. При открытой подсказке параметров пользователь жмёт Tab.
2. `moveToArgument` зовёт `argumentStop(state.doc.toString(), head, dir)` (`src/editor/lsp/signature.ts:403`).
3. Проблемный шаг: копируется весь документ, хотя `enclosingParen` смотрит назад на окно в 4000 символов, а `argumentSpans` читает до закрывающей скобки.

Где именно проблема: целый документ копируется ради локального окна.

Что меняем: брать `state.sliceDoc` вокруг каретки и сдвигать результат на смещение окна. Размер файла, на котором это заметно, не измеряли.

### 5. Тайм-аут передачи документов окном сравнения показывается как «File is read-only» (13a-9)

1. Окно сравнения отправляет `ADOPT` родительскому окну и ждёт `ADOPTED`. Через 15 секунд таймер вызывает `finish({ id })` без `docs` и без `error` (`src/editor/core/embeddedDocuments.ts:70-93`).
2. Проверка `models.every((model, i) => docs?.[i] === model.doc)` ложна, функция бросает ошибку `File is read-only: <пути>`.
3. Проблемный шаг: окно проекта могло просто не ответить (закрыто, занято), а пользователю сказано, что файлы только для чтения, и он может решить, что сохранить их нельзя.

Где именно проблема: путь тайм-аута и настоящее расхождение документов приходят в одну ветку с одним текстом.

Что меняем: тайм-аут завершает передачу явной ошибкой («окно проекта не ответило»), сообщение про read-only остаётся для настоящего расхождения. Строку добавляем в `en.json` и `zh.json`.

### 6. У файлов с отключённым анализом кода включены почти все LSP-плагины (13a-10)

1. Файл помечен `large`, показывается баннер «Code insight is disabled for this file because of its size» (`src/editor/core/model/document.ts:160-161`).
2. `lspExtensions` (`src/editor/lsp/index.ts:75-101`) всё равно ставит подсказки типов, линзы использований и реализаций, проверку орфографии, синтаксиса, лампочку, подсказку параметров, автодополнение и другое. Только `semanticExtension(ctx)` учитывает `ctx.large` (`src/editor/lsp/semantic/index.ts:556`).
3. Проблемный шаг: орфография без отступления на ошибки спрашивает бэкенд после каждой паузы (800 мс) и пишет сбой через `console.debug`.
4. Как бэкенд отвечает по таким файлам (отказывает сразу или считает), не проверяли. Если считает, отключённый режим экономит меньше, чем обещает баннер.

Где именно проблема: условие «большой файл» проверяет один плагин из многих.

Что меняем: один ранний возврат в `lspExtensions` для `ctx.large` либо общая проверка для плагинов, которым нужен анализ кода. Какие плагины всё же нужны большому файлу (например, подсветка), решаем при реализации.

### 7. Sticky scroll считает охватывающие заголовки до N раз за чтение (13a-11)

1. На каждый кадр прокрутки, ход каретки и правку замер sticky scroll делает цикл `for n = 1..stickyMaxLines` (по умолчанию 5, до 20) и на каждом шаге зовёт `enclosingHeaders` (`src/editor/core/cm/stickyScroll.ts:339-343`).
2. `enclosingHeaders` перебирает все сворачиваемые области бэкенда от начала файла и для каждой охватывающей зовёт `stickyHeaderLine`: обход синтаксического дерева и до 20 строк регулярных выражений (`stickyScroll.ts:~139-170`).
3. Проблемный шаг: заголовки самого глубокого прохода обычно уже содержат результаты предыдущих, но считаются заново.

Где именно проблема: повторный расчёт одного и того же набора заголовков для разных n.

Что меняем: считаем заголовки для первой видимой строки один раз, дальше проверяем условие цикла по номерам строк; кешируем `stickyHeaderLine` по началу области для текущего документа и дерева. Влияние на кадры не измеряли.

## Не меняется

- Видимое поведение: подчёркивания, метки, sticky-заголовки, подсказка параметров выглядят и работают как сейчас (кроме пунктов 1 и 5, где исправляем ошибку).
- Настройки, сочетания клавиш, протокол с бэкендом.
- Быстрое исправление опечатки и сверка слова в `typoAt`.

## Критерий проверки

- Пункт 1: тест с подменённым `spellCheck`, который отвечает после правки; метка не сдвигается.
- Пункт 3: открыть примерно 30 файлов, сохранить слово в словарь, посчитать вызовы reconfigure до и после. Не измеряли.
- Пункт 5: тест, где слушатель не отвечает: ошибка про отсутствие ответа, а не про read-only.
- Пункты 2, 4, 6, 7: замер профилировщиком до и после, не проводили; без замера пункт не берём в работу.
- Тексты ошибок: `src/platform/locales/textCatalog.test.ts`.

## Открытые вопросы

- Какие из пунктов 2, 4, 7 стоят правки без замера: не проверяли, для них нужен профиль на реальном файле.
- Пункт 6: как бэкенд ведёт себя на файлах выше порога, не проверяли.

## Решение

- Берём, пункты можно делать отдельными PR. Оценки: пункт 1 P3 S, пункт 5 P3 S, пункт 3 P3 S, пункт 6 P3 S, пункт 4 P3 S, пункты 2 и 7 P3 M, оба только после замера.
- Зависимости: пункт 1 правит те же три плагина, что `review-ea-closing-view-clears-diagnostics`; пункты 2 и 1 оба трогают `src/editor/lsp/diagnostics.ts`. Остальные независимы.

## Текст для GitHub issue

Все блоки ниже найдены чтением кода, не воспроизведены и не измерены, если не сказано иначе.

### Issue 1

Title: Typo, syntax-error and file-reference results are placed against a newer document

Summary

The three checks can apply a response computed for older text to the current document, so underlines are shifted until the next check finishes.

Mechanism

1. `run` takes `mine = ++seq`, awaits `whenSynced` and the backend call (`spelling.ts:268-300`, `syntaxErrors.ts:109-125`, `fileReferences.ts:150-167`).
2. While it is in flight the user types; `update` only reschedules the timer and does not touch `seq`, so `mine !== seq` stays false.
3. The answer is converted with `rangeToOffsets(view.state.doc, ...)` and stored with `setFileDiagnostics`; `diagnosticsSync.anchor` (`diagnostics.ts:263-271`) anchors it at the current document.

Expected vs actual

Expected: marks stay on the words they were computed for, or the stale answer is dropped. Actual: marks are shifted by the edit until the next check completes. `typoAt` still compares the word before applying a fix.

Proposed fix

Remember `view.state.doc` before the request and drop (or map) the result when it differs; or bump `seq` in `update` on `docChanged`.

How to verify

Unit test with a delayed fake `spellCheck`: type a character before the answer and assert that the mark is not shifted. Not reproduced.

### Issue 2

Title: Scrollbar marks do work proportional to all diagnostics on every keystroke and caret move

Summary

With thousands of diagnostics in one file, each edit and each caret move re-processes every mark.

Mechanism

1. `marksField.update` maps every `ProblemMark` into a new object on each doc change (`diagnostics.ts:217-228`); the `scrollbarMarks` facet re-flattens (`api.ts:472-474`).
2. The lane's measure calls `lineBlockAt` twice per mark (`lanes.ts:141-163`); `rows.size > MAX_RENDERED` counts distinct rows, so it does not stop the loop when marks collapse.
3. `selectionSet` schedules the same pass only to move the caret dash (`lanes.ts:99-112`).

Expected vs actual

Expected: cost bounded by what is drawn. Actual: cost proportional to the number of marks. Not measured.

Proposed fix

Measure the caret dash separately, skip the mark pass on `selectionSet`, break on iterations, map marks lazily.

How to verify

Open a file with 5 to 10 thousand diagnostics, type and move the caret, profile the lane's read phase. Not measured.

### Issue 3

Title: Any project settings write reconfigures every open document

Summary

`applySettings` runs for all open documents when any setting changes, including unrelated ones such as adding a word to the dictionary.

Mechanism

1. Settings writes replace `useProject.settings` (`spelling.ts:84-91`, `inlay.ts:37-40`).
2. The controller compares only the reference and calls `manager.applySettings()` (`controller.ts:454-462`).
3. Each document dispatches a reconfigure with eight rebuilt extensions plus `appearanceEffects` (`document.ts:677-710`, `:1316-1318`).

Expected vs actual

Expected: documents are reconfigured only when editor-relevant settings change. Actual: every open tab is reconfigured on every settings write. Not measured.

Proposed fix

Compare the editor-relevant slice before calling `applySettings`, or skip documents whose effect inputs are unchanged.

How to verify

Open about 30 files, save a dictionary word and count reconfigure dispatches before and after. Not measured.

### Issue 4

Title: Next/Previous Parameter copies the whole document into a string

Summary

Each Tab or Shift-Tab with parameter info open calls `state.doc.toString()`.

Mechanism

1. `moveToArgument` calls `argumentStop(state.doc.toString(), head, dir)` (`signature.ts:403`).
2. `enclosingParen` looks back at most 4000 characters and `argumentSpans` reads up to the closing parenthesis.

Expected vs actual

Expected: cost independent of file size. Actual: one full-document copy per keypress. Not measured on large files.

Proposed fix

Slice a window around the caret with `state.sliceDoc` and offset the result.

How to verify

File of a few MB, Tab inside a call with parameter info open, compare before and after. Not measured.

### Issue 5

Title: A timed-out hand-off from the comparison window is reported as "File is read-only"

Summary

When the project window does not answer within 15 seconds, the user sees a read-only error.

Mechanism

1. `handOff` emits `ADOPT` and waits for `ADOPTED`; the 15 s timer calls `finish({ id })` with no `docs` and no `error` (`embeddedDocuments.ts:70-93`).
2. `models.every((model, i) => docs?.[i] === model.doc)` is false, so it throws `File is read-only: <paths>`.

Expected vs actual

Expected: a message that the project window did not respond. Actual: a message that the files are read-only.

Proposed fix

Finish the timeout path with an explicit error and keep the read-only message for a real mismatch; add the new string to `en.json` and `zh.json`.

How to verify

Unit test with a listener that never replies. Not reproduced in the app.

### Issue 6

Title: Files with code insight disabled still get most LSP plugins

Summary

For a file marked `large`, only the semantic highlighting honours the flag; other plugins keep running. Suspected, not reproduced.

Mechanism

1. The banner says code insight is disabled (`document.ts:160-161`).
2. `lspExtensions` installs inlay hints, usages and implementation lenses, spelling, syntax errors, bulb, signature, completion and others regardless of `ctx.large` (`lsp/index.ts:75-101`); only `semanticExtension(ctx)` checks it (`semantic/index.ts:556`).
3. Spelling asks the backend after every 800 ms pause and logs failures with `console.debug`.

Expected vs actual

Expected: no code-insight requests for such files. Actual: requests are sent; how the backend answers for large files was not checked.

Proposed fix

Return early from `lspExtensions` for plugins that need code insight when `ctx.large`.

How to verify

Open a file above the large threshold and watch IPC calls while typing (`pnpm dev:status` and Tauri MCP `ipc_monitor`). Not run.

### Issue 7

Title: Sticky scroll recomputes enclosing headers once per sticky row on every read

Summary

The sticky scroll measure calls `enclosingHeaders` up to `stickyMaxLines` times per scroll frame, caret move and edit. Suspected, not measured.

Mechanism

1. The measure loops `for n = 1..stickyMaxLines` calling `enclosingHeaders(view.state, lineBelow(n))` (`stickyScroll.ts:339-343`).
2. Each call iterates all backend folds from the start of the file and runs `stickyHeaderLine` (syntax tree walk plus regex scan of up to 20 lines) for every enclosing fold (`stickyScroll.ts:~139-170`).

Expected vs actual

Expected: headers computed once per read. Actual: repeated for each row. Impact on frame time not measured.

Proposed fix

Compute headers for the first visible line once and check the loop condition by line numbers; cache `stickyHeaderLine` per fold start for the current document and tree.

How to verify

Large file with thousands of folds, scroll with a profiler before and after. Not measured.
