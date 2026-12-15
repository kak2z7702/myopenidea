# Find in Files упирается в мьютекс реестра документов: canonicalize под локом

Тип — производительность. Находка статического ревью снимка `main` (02-3), severity medium. Путь в коде мы прошли по исходникам, ничего не измеряли.

## Проблема

Пример: Find in Files по проекту на 100 тысяч файлов, в редакторе открыто несколько вкладок.

1. Пул поиска (до 12 потоков, `crates/ide-search/src/engine.rs:227`): для каждого файла `search_file` вызывает overlay (`crates/ide-search/src/engine.rs:324` или `:364`). Для Find in Files overlay — это `Documents::search_text_of` (`crates/ide-host/src/ops/search.rs:140`), для поиска по словам (кандидаты для references) — то же самое (`crates/ide-host/src/project.rs:2651`).
2. `search_text_of` вызывает `text_of`, тот вызывает `by_path`: `Self::lookup(&self.registry.lock(), path)` (`crates/ide-workspace/src/documents.rs:1416-1418`). Guard реестра живёт до конца выражения, то есть на весь `lookup`.
3. `lookup` (`crates/ide-workspace/src/documents.rs:640-648`): путь от обходчика не совпадает с ключом открытого документа, `reg.docs` не пуст, поэтому вызываем `dunce::canonicalize(path)`. Это `realpath`, несколько `lstat`. Здесь расходится: системные вызовы файловой системы идут под мьютексом реестра.
4. `text_of` вернул `None`, и `search_text_of` вызывает `native_to_ascii_for(path)` (`:462-469`), а тот снова `by_path`. Второй `canonicalize` под тем же мьютексом.
5. Все потоки поиска встают в очередь на одном мьютексе. На каждый файл добавляются два `realpath`, и они идут по одному, а не параллельно.
6. Тем временем любая операция над документом проекта (`with_doc`, `slot()`, `registry.lock()`, то есть набор текста) конкурирует с поиском за тот же мьютекс.

Колбэк watcher'а делает то же самое на каждый изменённый путь: `on_disk_changed` (`crates/ide-host/src/project.rs:859`) вызывает `reload_from_disk`, тот вызывает `by_path` (`crates/ide-workspace/src/documents.rs:1861`). `git checkout` на тысячи файлов даёт тысячи `realpath` под локом реестра.

Где именно проблема: `lookup` канонизирует путь, держа мьютекс реестра, а поиск зовёт его дважды на каждый файл проекта.

## Что меняем

- В `lookup` отпускаем лок реестра перед `canonicalize`: ищем `path`, при промахе отпускаем guard, канонизируем, снова берём лок и ищем канонический ключ. Сигнатуру придётся поменять, `lookup` сейчас получает уже взятый `&Registry`; места, где лок нужен на всё время (проверка в `save_as`), разберём отдельно.
- Даём поиску дешёвый overlay: один раз на поиск снимаем множество ключей открытых документов (пути и канонические пути) и обращаемся к `Documents` только для путей из этого множества. Для неоткрытых путей `native_to_ascii_for` берём сразу из `FileDefaults`.

## Не меняется

- Результаты поиска: открытые документы по-прежнему ищутся по тексту буфера, properties с native-to-ascii — по отображаемому тексту.
- Поиск открытого документа по пути через симлинк или с другим регистром продолжает работать через канонический путь.
- Публичный API `ide-search`.

## Критерий проверки

- Бенчмарк `ide_search::search_in_context` с настоящим overlay `Documents::search_text_of` и тремя открытыми документами на большом наборе файлов (можно расширить `crates/ide-search/benches/search.rs`). Сравниваем время до и после на 1 и на 12 потоках, результаты должны совпасть. Не измеряли.
- Тест, что открытый документ находится по пути через симлинк до и после правки.

## Открытые вопросы

- Реальный выигрыш не измеряли. На macOS `realpath` дороже, чем на Linux, но это навскидку.
- Снимок ключей на весь поиск: если документ открыли посреди поиска, он будет найден по тексту с диска. Нас это устраивает? Предлагаем считать допустимым.

## Текст для GitHub issue

Title: Find in Files serializes its worker threads on the document registry mutex (path canonicalization under the lock)

### Summary

For every file visited by Find in Files, the search overlay calls `Documents::search_text_of`, which canonicalizes the path twice while holding the document registry mutex. The search threads queue on that mutex, and typing in any open document contends with them. Found by code review; not measured.

### Mechanism

Find in Files over a large project with a few editor tabs open:

1. Search pool (up to 12 threads, `crates/ide-search/src/engine.rs:227`): `search_file` calls the overlay for each file (`crates/ide-search/src/engine.rs:324` or `:364`). The overlay is `Documents::search_text_of` (`crates/ide-host/src/ops/search.rs:140`; also word search at `crates/ide-host/src/project.rs:2651`).
2. `search_text_of` → `text_of` → `by_path`: `Self::lookup(&self.registry.lock(), path)` (`crates/ide-workspace/src/documents.rs:1416-1418`); the guard lives for the whole `lookup`.
3. `lookup` (`crates/ide-workspace/src/documents.rs:640-648`): the path is not a key of an open document and `reg.docs` is not empty, so it calls `dunce::canonicalize(path)` (a `realpath`, several `lstat`s) while holding the registry mutex.
4. `text_of` returns `None`, so `search_text_of` calls `native_to_ascii_for` (`:462-469`) → `by_path` again → a second `canonicalize` under the same mutex.
5. All search threads queue on this mutex; two `realpath`s per file run one at a time instead of in parallel.
6. Every document operation (`with_doc` → `slot()` → `registry.lock()`, e.g. typing) contends with the search for the same mutex.

The watcher does the same per changed path: `on_disk_changed` (`crates/ide-host/src/project.rs:859`) → `reload_from_disk` → `by_path` (`crates/ide-workspace/src/documents.rs:1861`), so a large `git checkout` issues thousands of `realpath`s under the registry lock.

### Expected vs actual

- Expected: search threads read files in parallel; the registry lock is held only for map lookups.
- Actual (by code reading): filesystem syscalls run under the registry mutex, twice per searched file.

### Proposed fix

- In `lookup`, look up `path`; on a miss release the guard, canonicalize, re-lock and look up the canonical key.
- Give the search a cheap overlay: snapshot the open document keys (paths and canonical paths) once per search and call into `Documents` only for paths in that set; resolve `native_to_ascii_for` from `FileDefaults` directly for paths that are not open.

### How to verify

Benchmark `ide_search::search_in_context` with the real `Documents::search_text_of` overlay and 3 open documents over a large fixture (e.g. by extending `crates/ide-search/benches/search.rs`), before/after, with 1 and 12 threads; results must be identical. Not measured yet.

## Решение

- Решение: берём с поправкой
- Приоритет: P1, сложность S
- Что поправить в proposal перед apply: узко. Вынести канонизацию из by_path, повторно проверить исходный и канонический ключи, исключить второй поиск для закрытого файла, сохранить атомарные проверки при open, save_as, copy_as. Фиксированный снимок ключей на весь поиск не делать: возможны пропуски симлинков и несохранённых изменений документов, открытых позже.
- Порядок и зависимости: после review-editor-minor-fixes 02-4, до 02-8 (общий documents.rs, последовательно). Другие файлы: ide-search/benches/search.rs, тесты ide-workspace.
- Не проверено: величина ускорения не измерена.
