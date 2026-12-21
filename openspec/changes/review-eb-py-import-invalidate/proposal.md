## Проблема

Каждая правка в Python-файле сбрасывает кэши подклассов проекта, даже если правка не трогала импорты. Нашли статическим чтением, не запускали и не измеряли.

1. Пользователь печатает в `.py`-файле. `MarkersPlugin.update` в `src/editor/navigation/implementationGutter.ts` (около строки 932) на каждый `docChanged` вызывает `invalidatePythonImports(ctx.path)`, какой бы ни была правка. То же происходит в `destroy` (около строки 1026).
2. `invalidateImports` в `src/editor/navigation/inheritanceGraph.ts` (около строки 246) удаляет запись `imports` этого файла и, если она была, очищает `answers`, `subclasses` и `projectSubclasses`. Комментарий в коде: любой импортёр мог пройти по реэкспорту через этот файл.
3. Через 500 мс debounce проход вызывает `resolver.subclassesIn(path)`. Так как `subclasses` пусто, `collectSubclasses` (около строки 387) заново перебирает все подклассы классов файла пачками по 128 и заново резолвит базы через `index.resolve`. Импорты файлов, чьи записи остались в `imports`, заново не читаются; читается только импорт самого изменённого файла, если он снова нужен. Это поправка к первоначальному описанию в отчёте, где говорилось про перечитывание импортов всех подклассов.
4. Эта запись `imports` возвращается, поэтому следующая правка снова всё сбрасывает.
5. Проблемный шаг: сброс срабатывает на каждую правку, а не на правку строк `import` / `from`.

Где именно проблема: условие сброса не смотрит, что именно изменилось в файле.

Тяжесть оценили сами: средняя по отчёту, но после поправки к шагу 3 скорее низкая-средняя, потому что чтений через IPC на правку почти нет, остаётся пересчёт резолва.

## Что меняем

- Сбрасываем кэши только если правка задевает строки импорта: сравниваем изменённые строки с `from` / `import` или храним хэш строк импорта файла и сверяем его перед сбросом.
- Ответы и подклассы других файлов оставляем.
- В `destroy` поведение не меняем, пока не выяснили, зачем там сброс (см. открытые вопросы).

## Не меняется

- Результат разметки: те же иконки наследования.
- Инвалидация при изменении других файлов и при `onServerSettled`.
- Java и остальные языки.

## Критерий проверки

- Юнит-тест на `invalidateImports` и условие сброса: правка комментария не очищает `subclasses`, правка строки `import` очищает.
- Вручную: открыть Python-класс с большим числом подклассов, набрать символ в комментарии, посчитать вызовы `subclassesIn` / `collectSubclasses` за проход (ожидаем 0 новых пересчётов). Не измеряли.
- Размер выигрыша не знаем: сколько стоит пересчёт на большом проекте, не замеряли.

## Открытые вопросы

- Зачем сброс в `destroy` (закрытие вкладки): чтобы забыть файл или чтобы подхватить несохранённое состояние? Не проверяли.
- Может ли правка не в строке импорта изменить реэкспорт (например, `__all__` или условный импорт внутри блока)? Не проверяли.

## Решение

- Берём с поправкой: описание механизма уточнено (импорты других файлов не перечитываются). Оценка: P3, сложность S (помечено как оценка).
- Зависимости: нет. Общий файл `implementationGutter.ts` с `review-eb-inheritance-cache-bump` и с пунктом про маркеры в `review-eb-minor-fixes`; править по очереди.

## Текст для GitHub issue

Title: Typing in a Python file drops the project subclass caches on every edit

Summary

`MarkersPlugin.update` invalidates the Python import cache and the subclass answers for the edited file on every document change, even when no import line changed. The next gutter pass resolves all subclasses of the file's classes again. Found by static reading; not reproduced and not measured.

Steps / mechanism

1. The user types in a `.py` file. `src/editor/navigation/implementationGutter.ts` (`update`, ~line 932) calls `invalidatePythonImports(ctx.path)` for every `docChanged` (and again in `destroy`, ~line 1026).
2. `invalidateImports` (`src/editor/navigation/inheritanceGraph.ts`, ~line 246) deletes the file's `imports` entry and clears `answers`, `subclasses` and `projectSubclasses` when the entry existed.
3. After the 500 ms debounce `fillMarkers` calls `resolver.subclassesIn(path)`, which runs `collectSubclasses` (~line 387) over every subclass in batches of 128 and resolves each base again. Imports of other files stay cached, so the repeated work is mostly resolving, plus re-reading the edited file's own imports.
4. The edited file's `imports` entry is restored by that pass, so the next keystroke repeats the cycle.

Expected vs actual

- Expected: an edit that does not touch `import` / `from` lines keeps the caches.
- Actual: every edit clears them.

Proposed fix

Invalidate only when the edit touches import lines (compare changed lines with `from` / `import`, or keep a hash of the file's import lines and compare before clearing). Keep answers of unrelated files.

How to verify

- Unit test: a comment edit keeps `subclasses`, an import-line edit clears them.
- Manual: open a Python class with many subclasses, type in a comment, count `subclassesIn` recomputations per pass (expect none). Not run.
- No measurement of the actual cost exists; the severity is suspected, not confirmed.
