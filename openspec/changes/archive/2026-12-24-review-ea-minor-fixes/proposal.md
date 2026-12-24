# Мелкие находки ревью src/editor (a-l): устаревший ответ проверок, метки диагностик, текст ошибки

Пакет мелких находок (после сверки осталось три) статического ревью `src/editor`. Код читали, ничего не собирали и не измеряли. Каждый пункт можно брать отдельным PR; в одну задачу их объединяет только то, что они мелкие.

## Проблема

Пункты ниже. В каждом: шаги, проблемный шаг словами, одна строка «где именно проблема».

### 1. Ответ проверки опечаток, синтаксиса и путей кладётся на более новый текст (13a-1)

1. Пользователь делает паузу. Через 500-800 мс плагин зовёт `run`, тот берёт `mine = ++seq`, ждёт `whenSynced` и отправляет запрос в бэкенд: `spellCheck`, `structure.syntaxErrors`, `webUnresolvedReferences` (`src/editor/lsp/spelling.ts:269-302`, `syntaxErrors.ts:113-129`, `fileReferences.ts:150-176`).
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

### 5. Тайм-аут передачи документов окном сравнения показывается как «changed on disk» или «File is read-only» (13a-9)

1. Окно сравнения отправляет `ADOPT` родительскому окну и ждёт `ADOPTED`. Через 15 секунд таймер вызывает `finish({ id })` без `docs` и без `error` (`handOff` в `src/editor/core/embeddedDocuments.ts`).
2. `refused = models.filter((model, i) => docs?.[i] !== model.doc)` при пустом `docs` содержит все документы.
3. Проблемный шаг: для обычных документов пользователь видит «<путь> changed on disk», для доступных только на чтение — «File is read-only». Окно проекта просто не ответило, на диске ничего не менялось. Текст «changed on disk» появился в #11594, ветка тайм-аута осталась прежней.

Где именно проблема: тайм-аут и настоящий отказ приходят в одну ветку с одним текстом.

Что меняем: тайм-аут завершает передачу явной ошибкой («окно проекта не ответило»), прежние сообщения остаются для настоящего отказа. Строку добавляем в `en.json` и `zh.json`.

## Не меняется

- Видимое поведение: подчёркивания и метки выглядят и работают как сейчас (кроме пунктов 1 и 5, где исправляем ошибку).
- Настройки, сочетания клавиш, протокол с бэкендом.
- Быстрое исправление опечатки и сверка слова в `typoAt`.

## Критерий проверки

- Пункт 1: тест с подменённым `spellCheck`, который отвечает после правки; метка не сдвигается.
- Пункт 5: тест, где слушатель не отвечает: ошибка про отсутствие ответа, а не про read-only или изменения на диске.
- Пункт 2: замер профилировщиком до и после, не проводили; без замера пункт не берём в работу.
- Тексты ошибок: `src/platform/locales/textCatalog.test.ts`.

## Открытые вопросы

- Пункт 2: сколько меток должно быть в файле, чтобы проход стал заметен. Не измеряли.

## Снято при сверке 2026-12-22

Сверяли с upstream/main 87f5a2882 чтением кода, ничего не запускали. Номера оставшихся пунктов прежние.

- Пункт 3 (переконфигурация всех документов при записи настроек): не стоит делать. Механизм верный (`controller.ts`, подписка на `useProject`), но настройки пишет сам пользователь разовым действием, а не при наборе.
- Пункт 4 (`doc.toString()` по Tab в подсказке параметров): не стоит делать. Одна копия текста на нажатие Tab при открытой подсказке.
- Пункт 6 (плагины в файлах без анализа кода): не стоит делать. Бэкенд сам отвечает сразу: `ops/spell.rs` возвращает пустой список при `snap.large`, такие же проверки есть в `ops/syntax.rs` и `ops/lsp.rs`. Остаётся дешёвый вызов на паузу в наборе.
- Пункт 7 (повторный расчёт заголовков sticky scroll): не стоит делать. Не больше `stickyMaxLines` (по умолчанию 5) проходов по охватывающим областям, замера нет.

## Решение

- Пункты делаем отдельными PR, польза у всех низкая. Оценки: пункт 1 P3 S, пункт 5 P3 S, пункт 2 P3 M и только после замера.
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

### Issue 5

Title: A timed-out hand-off from the comparison window is reported as "changed on disk"

Summary

When the project window does not answer within 15 seconds, the user is told that the files changed on disk (or are read-only).

Mechanism

1. `handOff` emits `ADOPT` and waits for `ADOPTED`; the 15 s timer calls `finish({ id })` with no `docs` and no `error` (`embeddedDocuments.ts:70-93`).
2. With no `docs`, every model counts as refused, so it throws `<path> changed on disk` (or `File is read-only` for read-only ones).

Expected vs actual

Expected: a message that the project window did not respond. Actual: a message that the files changed on disk or are read-only.

Proposed fix

Finish the timeout path with an explicit error and keep the existing messages for a real refusal; add the new string to `en.json` and `zh.json`.

How to verify

Unit test with a listener that never replies. Not reproduced in the app.

## Итог

Дата: 2026-12-24. Код читали на upstream/main 0fa5739f7, ничего не собирали и не запускали.

Вердикт: не делаем.

Причина: последствия короткие и только на экране. Быстрое исправление опечатки сверяет слово с текстом, поэтому документ не портится.

Что осталось реальным, но не стоит PR:

- Пункт 1: подчёркивания сдвинуты до следующей проверки.
- Пункт 2: лишняя работа при тысячах диагностик, замера нет.
- Пункт 5: тайм-аут окна сравнения показан как «changed on disk». Правки остаются в окне сравнения.
