## Проблема

Любая правка или сохранение одного документа сбрасывает кэш маркеров наследования у всех остальных. Нашли статическим чтением, не запускали и не измеряли.

1. Пользователь печатает в документе A. `MarkersPlugin.update` в `src/editor/navigation/implementationGutter.ts` (около строки 930) на каждый `docChanged` делает `changes++`. Счётчик `changes` общий на модуль.
2. Пользователь сохраняет A. Приходит `fsChanged`; `watchChanges` (около строки 120) делает `changes++`, если путь не подпадает под `OUTPUT_PATH`, и дальше вызывает `refreshSoon()` у всех живых плагинов.
3. Для документа B `markersOf` (около строки 153) видит `entry.changes !== changes` и отдаёт пустой кэш. Следующий проход для B заново спрашивает сервер обо всех реализациях.
4. В заголовочном комментарии файла сказано, что jdtls для каждого поиска реализаций обходит всё рабочее пространство, то есть эти запросы дорогие.
5. Сохранённый файл A тоже перезапрашивает всех своих кандидатов, хотя текст не менялся.
6. Проблемный шаг: сброс срабатывает на правку, которая не может изменить наследование, например на символ в теле метода или на сохранение без изменений.

Сброс задуман сознательно: в другом файле может появиться новая реализация. Но он не ограничен правками, которые способны менять наследование.

Где именно проблема: общий счётчик `changes` растёт на каждую правку и каждое сохранение без разбора, что именно изменилось.

## Что меняем

- Не увеличиваем `changes`, если правка не меняет объявления типов и классов (смотрим изменённые диапазоны или outline).
- Для эха сохранения того документа, который показывает сам плагин, и текст которого не изменился, не увеличиваем `changes` и не зовём `refreshSoon` для него. Для других файлов поведение остаётся.
- Конкретный способ определения «объявления не менялись» выбираем при работе над change, варианты в открытых вопросах.

## Не меняется

- Результаты маркеров: все реальные новые реализации по-прежнему подхватываются.
- Инвалидация при `onServerSettled`, `languageServerRemoved` и `lspRefresh`.
- Python-граф наследования (отдельный change `review-eb-py-import-invalidate`).

## Критерий проверки

- Юнит-тест на условие приращения счётчика: правка тела метода не увеличивает `changes`, правка строки с `class` / `interface` / `extends` увеличивает.
- Вручную: Java-проект, разделённый редактор, печатать в одной панели и считать `lspImplementations` для другой в IPC-мониторе (ожидаем 0 лишних); сохранить один и тот же файл дважды без правок. Не измеряли.
- Размер выигрыша не знаем.

## Открытые вопросы

- Как надёжно понять, что правка не меняет объявления: сравнить outline до и после (дорого, нужен запрос) или смотреть изменённые строки по регулярному выражению (дёшево, может ошибаться)? Не проверяли. Помним про правило: регулярки без lookbehind.
- Нужно ли после правки в A спрашивать B заново, если A содержит аннотации или наследование, влияющее на B? Не проверяли.
- Что именно приходит в `fsChanged` при сохранении без изменений, не проверяли.

## Решение

- Берём. Оценка: P2, сложность M (помечено как оценка).
- Зависимости: нет. Общий файл `implementationGutter.ts` с `review-eb-py-import-invalidate` и пунктом про маркеры в `review-eb-minor-fixes`; править по очереди.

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

Skip the bump when the edit does not touch type or class declarations (compare the outline or the changed ranges), and for the save echo of the document the plugin itself shows when its text is unchanged. Keep the bump for edits in other files.

How to verify

- Unit test for the condition that increments `changes`.
- Manual: Java project with a split view; type in one pane and count `lspImplementations` calls for the other in the IPC monitor; save the same file twice without changes. Not run.
- Nothing measured; the cost is inferred from the header comment, so this is suspected, not confirmed.
