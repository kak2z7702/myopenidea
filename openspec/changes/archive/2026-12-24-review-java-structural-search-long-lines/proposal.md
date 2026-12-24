# Structural Search и Locate Duplicates работают квадратично на файлах с очень длинными строками

> Берём в работу. Решения — в `design.md`, шаги — в `tasks.md`; если текст ниже с ними расходится, верны они. Главное отличие: `line_text` не обрезаем, а удаляем, его никто не читает. Столбцы считаем по опорным точкам, а не ASCII-путём или курсором. Сверено с upstream/main 120038144.

Тип — производительность. Нашли при статическом ревью main. Рост стоимости виден в коде, на минифицированном файле не воспроизводили.

## Проблема

1. Пользователь запускает Search Structurally (например `$A.length`) по проекту. `search_structurally` гоняет файлы через rayon и для каждого зовёт `search_text` (`crates/ide-analysis/src/structural.rs:191-216`).
2. `search_text` строит `Lines::new(text)` и для каждого совпадения зовёт `lines.range(start, end)` (два вызова `pos`) и `lines.line_text(start)`. Все совпадения файла собираются в `Vec` до того, как применяется `max_matches` (`structural.rs:236-256`).
3. `Lines::pos` (`crates/ide-analysis/src/lines.rs:21-27`) переводит байтовое смещение в столбец UTF-16, проходя `chars()` от начала строки до смещения. Стоимость растёт с длиной строки на каждый вызов.
4. Файл из одной длинной строки (минифицированный бандл) проходит загрузку: `load` отбрасывает только файлы больше лимита code insight (по умолчанию 5 МБ, `DEFAULT_CODE_INSIGHT_LIMIT_MB`), длину строки не проверяет (`crates/ide-host/src/ops/analysis.rs:37-49`).
5. Здесь расходится: при строке 1,5 МБ и 20 000 совпадений получается порядка 20 000 раз по 1,5 млн шагов, около 6e10 шагов (оценка по коду, не замер), то есть минуты процессора на потоке rayon. Отмена проверяется только между файлами.
6. Locate Duplicates страдает так же: `fragment` (`crates/ide-analysis/src/duplicates.rs:311`) на каждый фрагмент заново строит `Lines::new(&d.text)` (проход по всему файлу) и дважды зовёт `pos`. Групп до 500, фрагментов в них много.

7. Есть и расход памяти: `line_text: lines.line_text(range.start).to_owned()` копирует всю строку на каждое совпадение, и до применения `max_matches` (по умолчанию 5000) в памяти лежат копии для всех совпадений файла. Строка 1 МБ и 5000 совпадений — около 5 ГБ (оценка по коду, не замер). `text` совпадения при этом ограничен `MAX_MATCH_TEXT`, а строка нет.

Где именно проблема: перевод смещения в столбец идёт с начала строки на каждое совпадение, а индекс строк в `fragment` пересобирается на каждый фрагмент.

## Что меняем

- В `Lines::pos`: если строка ASCII (проверяем один раз на строку), столбец равен разности байтов. Либо идём по совпадениям по порядку с бегущим курсором, тогда суммарная стоимость O(длина строки).
- В `search_text` проверяем `cancel` и останавливаемся после `max` совпадений внутри файла.
- Ограничиваем `line_text` окном вокруг совпадения, как `text`. Кто в интерфейсе читает `lineText` и ждёт ли он начала строки, проверяем до правки.
- В `fragment` переиспользуем один `Lines` на документ.

## Не меняется

- Результаты: те же диапазоны, столбцы в UTF-16, тот же текст совпадений. Исключение — `line_text` у очень длинных строк, он станет короче.
- Лимиты `max_matches`, `MAX_MATCH_TEXT`, `MAX_GROUPS`, `MAX_FRAGMENT_TEXT`.
- Правило, что файл больше лимита code insight не обрабатывается.

## Вне объёма

- Прерывание разбора tree-sitter внутри файла и ограничение длины `replacement`.
- Показ результатов на длинной строке в Find Usages (`review-x-usage-previews-whole-files`).

## Критерий проверки

- Существующие тесты `lines.rs` (UTF-16 столбцы и строки) остаются зелёными, плюс тест на ASCII и не-ASCII в одной длинной строке. Не писали и не запускали.
- Замер: структурный поиск `$A.length` по сгенерированному минифицированному JS-файлу около 1 МБ, время до и после. Не измеряли.
- Для Java и `pnpm eval` изменение не относится: код не в Java-расширении и не в протоколе. Отдельно `cargo test -p ide-analysis` целиком, так как меняется внутренний API крейта. Не запускали.

## Открытые вопросы

- Бывает ли в реальных проектах такой файл под лимитом и не исключённый областью поиска: не проверяли.
- Достаточно ли ASCII-пути, или в минифицированных бандлах часто бывает не-ASCII: не проверяли, поэтому предпочитаем вариант с бегущим курсором.

## Решение

- Решение: берём.
- Приоритет P2, сложность S (наша оценка).
- Общие файлы: `crates/ide-analysis/src/lines.rs`, `structural.rs`, `duplicates.rs`. `review-java-duplicates-memory` уже смержен (#11618).

## Сверка 2026-12-22

Сверяли с upstream/main 87f5a2882 чтением кода, ничего не запускали.

- Живой, польза средняя: Structural Search запускают редко, но один закоммиченный минифицированный бандл может занять гигабайты памяти. Сложность S, риск низкий.
- Доказательство: тест на сгенерированной строке около 1 МБ с тысячами совпадений, проверяем число совпадений, столбцы и суммарную длину `line_text`; время до и после.

## Текст для GitHub issue

Title: Search Structurally and Locate Duplicates are quadratic on files with very long lines

**Summary**

`Lines::pos` converts a byte offset to a UTF-16 column by walking the line from its start on every call. Structural search calls it twice per match, so a file with one very long line and many matches costs matches times line length. Locate Duplicates also rebuilds the line index for every fragment. Suspected from code reading; not reproduced on a real minified file.

**Mechanism**

1. `search_structurally` runs files through rayon and calls `search_text` (`crates/ide-analysis/src/structural.rs:191-216`).
2. For each match, `search_text` calls `lines.range` (two `pos` calls) and `lines.line_text`. All matches of a file are collected before `max_matches` is applied (`structural.rs:236-256`).
3. `Lines::pos` (`crates/ide-analysis/src/lines.rs:21-27`) sums `char::len_utf16` over the line prefix, which is O(line length).
4. A minified bundle (one line) under the code-insight size limit (default 5 MB; `load` in `crates/ide-host/src/ops/analysis.rs:37-49` only rejects larger files) is processed.
5. With a 1.5 MB line and 20,000 matches that is roughly 6e10 character steps by code estimate (not measured), on a rayon thread; cancellation is checked only between files.
6. `fragment` in `crates/ide-analysis/src/duplicates.rs:311` calls `Lines::new(&d.text)` for each fragment (O(file)) and then `pos` twice, up to 500 groups.

**Expected vs actual**

- Expected: cost grows with the number of matches, not with matches times line length.
- Actual: minutes of CPU for one pathological file, uncancellable until it finishes.

**Proposed fix**

- For ASCII lines (checked once per line) column equals the byte difference; or walk matches in order with a running cursor.
- Check `cancel` inside `search_text` and stop after `max` matches within a file.
- Reuse one `Lines` per document in `fragment`.

**How to verify**

Not measured, not reproduced. Suggested: structural search for `$A.length` over a generated ~1 MB minified JS file, time before and after, plus unit tests for ASCII and non-ASCII columns on one long line and `cargo test -p ide-analysis`. Nothing was run for this issue.
