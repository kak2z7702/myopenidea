## Проблема

Любая правка или сохранение одного документа сбрасывает кэш маркеров наследования у всех остальных. Нашли статическим чтением, не запускали и не измеряли.

1. Пользователь печатает в документе A. `MarkersPlugin.update` в `src/editor/navigation/implementationGutter.ts` (строка 975) на каждый `docChanged` делает `changes++`. Счётчик `changes` общий на модуль.
2. Пользователь сохраняет A. Приходит `fsChanged`; `watchChanges` (`fsChanged`, строка 151) делает `changes++`, если путь не подпадает под `OUTPUT_PATH`, и дальше вызывает `refreshSoon()` у всех живых плагинов.
3. Пока пользователь печатает в A, документ B сам не обновляется: проход для него запускают сохранение, прокрутка или фокус. Тогда `markersOf` (строка 187) видит `entry.changes !== changes` и отдаёт пустой кэш. Следующий проход для B заново спрашивает сервер обо всех реализациях.
4. В заголовочном комментарии файла сказано, что jdtls для каждого поиска реализаций обходит всё рабочее пространство, то есть эти запросы дорогие.
5. Сохранённый файл A тоже перезапрашивает всех своих кандидатов, хотя текст не менялся.
6. Проблемный шаг: сброс срабатывает на правку, которая не может изменить наследование, например на символ в теле метода или на сохранение без изменений.

Сброс задуман сознательно: в другом файле может появиться новая реализация. Но он не ограничен правками, которые способны менять наследование.

Где именно проблема: общий счётчик `changes` растёт на каждую правку и каждое сохранение без разбора, что именно изменилось.

## Что меняем

- В `fsChanged` не увеличиваем `changes`, если изменены только файлы, открытые в редакторах (`editorsFor(path).length`), и ничего не создано и не удалено. Их правки уже учтены в `update` по `docChanged`, а внешнее изменение открытого файла придёт правкой документа.
- `refreshSoon()` в этом случае оставляем: у A кэш действителен, и проход обойдётся без запросов, а B перечитает своё, потому что счётчик вырос ещё при правке A.
- То же условие применяем в `watchOtherFiles` (`navigation/recursionGutter.ts`) к документу, которому принадлежат иконки: сохранение своего файла не должно стирать его `memo`.
- Разбирать, задевает ли правка объявления типов, не берём: регулярное выражение по строкам может ошибиться, и новая реализация не появится.

## Не меняется

- Результаты маркеров: все реальные новые реализации по-прежнему подхватываются.
- Инвалидация при `onServerSettled`, `languageServerRemoved` и `lspRefresh`.
- Python-граф наследования (отдельный change `review-eb-py-import-invalidate`).

## Критерий проверки

- Юнит-тест: `fsChanged` с `modified` из одного открытого файла не заставляет заново спрашивать реализации этого файла; файл без редактора, созданный или удалённый файл сбрасывает кэш, как сейчас.
- Вручную: сохранить Java-файл и посчитать `lspImplementations` в IPC-мониторе, для сохранённого файла ожидаем 0. Не измеряли.
- Размер выигрыша не знаем.

## Открытые вопросы

- Есть ли серверы, которые обновляют реализации только после сохранения (clangd с фоновым индексом)? Не проверяли.

## Решение

- Берём. Оценка: P2, сложность S (помечено как оценка).
- Зависимости: нет. Общий файл `implementationGutter.ts` с `review-eb-py-import-invalidate` и пунктом про маркеры в `review-eb-minor-fixes`; править по очереди.

## Сверка 2026-12-22

Сверяли с upstream/main 87f5a2882 чтением кода, ничего не запускали.

- Живой, польза между низкой и средней: дорогой поиск реализаций описан для jdtls, а по умолчанию Java обслуживает java-analyzer, его цену не измеряли. Механизм: после паузы в наборе файл спрашивает все реализации, а сохранение спрашивает их ещё раз. Риск низкий-средний: важно не пропустить внешнее изменение.
- Главную стоимость даёт сохранение, а не набор в соседнем документе, поэтому решение сузили, раздел «Что меняем» переписан.

## Текст для GitHub issue

Title: Every edit or save invalidates the cached inheritance markers of all open documents

Summary

The module-level counter `changes` in the implementation gutter is bumped on every document change and every non-output file save. Every other open document then drops its marker cache and asks the server for all implementations again, even when the edit cannot change inheritance. Found by static reading; not reproduced and not measured.

Steps / mechanism

1. Typing in document A runs `MarkersPlugin.update` (`src/editor/navigation/implementationGutter.ts`, ~line 930), which does `changes++` on every `docChanged`.
2. Saving A emits `fsChanged`; `watchChanges` (~line 120) does `changes++` unless the path matches `OUTPUT_PATH`, then calls `refreshSoon()` on all live plugins.
3. `markersOf` (~line 153) for document B sees `entry.changes !== changes` and returns an empty cache, so the next pass re-asks the server for every candidate.
4. The file header says jdtls walks the whole workspace per implementation search, so each such pass is expensive.
5. A just-saved file also re-asks all its candidates although its own text key is unchanged.

Expected vs actual

- Expected: an edit that does not change type declarations, and the echo of saving unchanged text, keep the caches of other documents.
- Actual: every edit and save invalidates all of them. The invalidation is deliberate (a new implementation can appear in another file) but is not limited to edits that can affect inheritance.

Proposed fix

Do not bump `changes` for an `fsChanged` whose paths are all modified files open in an editor: their edits were already counted by `docChanged`. Keep the bump for created, removed and closed files. Apply the same condition to the saved document's own memo in `watchOtherFiles`.

How to verify

- Unit test for the condition that increments `changes`.
- Manual: save a Java file and count `lspImplementations` for it in the IPC monitor (expect 0). Not run.
- Nothing measured; the cost is inferred from the header comment, so this is suspected, not confirmed.
