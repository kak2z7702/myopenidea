# Направляющие отступов на каждом движении каретки сканируют блок до 10 000 строк

Находка статического ревью `src/editor` (13a-4). Код читали, замеров нет.

## Проблема

1. Пользователь двигает каретку или правит текст. Плагин направляющих в `update` видит `selectionSet` или `docChanged` и зовёт `build` (`src/editor/core/cm/indentGuides.ts:391-399`, `:238`).
2. `build` вызывает `caretGuide` и `braceGuide` (`:300-301`). Оба в итоге зовут `blockGuide`, который идёт вниз от строки, открывающей блок, до последней более глубокой строки. Лимит `BLOCK_SCAN = 10_000` строк (`:149`, `:162`). На каждой строке `doc.line(n).text` и разбор отступа.
3. `caretGuide` до этого идёт вверх от строки каретки к строке, открывающей блок, с тем же лимитом (`:183`).
4. Проблемный шаг: сканирование не ограничено видимой областью, хотя декорации ставятся только на видимые строки, а граница `to` направляющей нужна лишь для сравнения с номерами видимых строк.
5. Стоимость пропорциональна размеру блока, на котором стоит каретка: большая функция, объект, длинный XML или JSON-элемент. Обычная вложенность в класс с короткими методами стоит мало, потому что сканирование останавливается на первой строке с тем же отступом. В отчёте стояло «каретка внутри класса на тысячи строк»; по коду это точно только для блока, на отступе которого стоит каретка.

Где именно проблема: границу направляющей ищем по всему блоку, а нужна она только в пределах окна просмотра.

## Что меняем

- Ограничиваем сканирование вниз последней видимой строкой плюс запас; для `caretGuide` проверку `caretLine.number <= guide.to` сохраняем, она лежит в видимой области.
- Кешируем результат на пару документ и стартовая строка, чтобы перемещение каретки внутри одного блока не пересчитывало его заново.
- Сканирование вверх у `caretGuide` ограничиваем тем же способом или переиспользуем прошлую направляющую, пока новая строка каретки внутри неё.

## Не меняется

- Внешний вид направляющих, цвета, радужный режим, подсветка скобок.
- Правило, какая направляющая считается активной (как в IDEA `IndentsModel.getCaretIndentGuide`).
- Лимит `LONG_LINE` и поведение на минифицированных строках.

## Критерий проверки

- Существующие тесты направляющих проходят без правок ожиданий; добавляем тест: направляющая блока, выходящего за видимую область, закрашивается на всех видимых строках как раньше.
- Профиль `build` на файле в 20 тысяч строк с кареткой в блоке на тысячи строк, клавиша вниз зажата: до и после. Не измеряли.

## Открытые вопросы

- Реальный вклад в задержку набора: не измеряли, подозрение по коду. Если на практике блоки столько не бывают, меняем приоритет на P3.
- Нужна ли активная направляющая, граница которой за пределами окна, где-то ещё (например, в линзах кода, `syncLenses`): не проверяли.

## Решение

- Берём с поправкой (область затрагиваемых случаев уже, чем в отчёте). Приоритет P3, сложность S (оценка).
- Зависимости: нет. Общие файлы: `src/editor/core/cm/indentGuides.ts`.

## Текст для GitHub issue

Title: Indent guides scan up to 10,000 lines on every caret move and keystroke

Summary

`build` in the indent guides plugin recomputes the active guide on each selection or document change. The scan for the end of the caret's block is bounded by 10,000 lines, not by the viewport. Found by reading the code; not measured, not reproduced.

Mechanism

1. `update` calls `build` when `u.selectionSet || u.docChanged` (`src/editor/core/cm/indentGuides.ts:391-399`).
2. `build` calls `caretGuide` and `braceGuide` (`:300-301`).
3. `caretGuide` walks up from the caret line (up to `BLOCK_SCAN`, `:183`), then `blockGuide` walks down to the last deeper line (up to `BLOCK_SCAN`, `:162`), reading `doc.line(n).text` for each line.
4. Only visible lines get decorations, so the scan beyond the viewport is only used for the `to` bound of the guide.

Expected vs actual

- Expected: per-keystroke cost does not depend on the size of the block off screen.
- Actual: a caret on the indentation of a block thousands of lines long (a large function, object literal, XML or JSON element) costs thousands of line lookups per arrow key press. Short blocks stop at the first line with the same indent and are cheap.

Proposed fix

Stop the downward scan at the last visible line plus a margin, cache the result per document and start line, and reuse the previous caret guide while the caret stays inside it.

How to verify

Open a file of about 20k lines, put the caret in a block thousands of lines long, hold the Down arrow and profile `build` before and after. Not measured yet.

## Итог

2026-12-22. Не стоит делать. Сверяли с upstream/main 87f5a2882 чтением кода, замера нет.

- Скан вниз на месте (`blockGuide`, `src/editor/core/cm/indentGuides.ts`, `BLOCK_SCAN = 10_000`), но условие уже, чем описано. `caretGuide` доходит до него, только если столбец каретки кратен отступу и ближайшая сверху строка с отступом не больше этого столбца стоит ровно на нём. Каретка в конце строки кода обычно останавливается на первой же строке. `braceGuide` работает, только когда каретка у парной фигурной скобки.
- Худший случай — 10 000 коротких строк за нажатие, и нужен блок такой длины. Кеш и ограничение видимой областью добавят сложность ради редкого положения каретки.
- Вернуться стоит, если профиль набора покажет `build` заметным.
