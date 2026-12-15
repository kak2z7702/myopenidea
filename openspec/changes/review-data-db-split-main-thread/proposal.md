# Разбивать SQL на statements не на главном потоке и без 20 байт памяти на символ

Тип — производительность (подвисание UI). Severity по ревью — medium.

## Проблема

Нашли при статическом ревью снимка `main`. Путь по коду подтверждён, время и память не замеряли.

1. Пользователь запускает SQL Scripts, Run SQL Script… на дампе в 200 МБ. Фронтенд передаёт весь текст в `db_statements(id, text, 0, text.length)` (`src/features/database/treeActions.ts:345`).
2. `db_statements` объявлена синхронной командой (`crates/ide-host/src/ops/db.rs:485-500`). Синхронные команды становятся синхронными командами Tauri (`src-tauri/src/commands/mod.rs:94-105`), а Tauri выполняет их на главном потоке — это прямо написано в шапке `src-tauri/tests/blocking_commands.rs:1-2`. Команды в списке `OFF_MAIN_THREAD` этого теста нет.
3. `statements_in` вызывает `split_with` (`crates/ide-db/src/split.rs:899-907`). Для MySQL он дополнительно разбивает всё, что выше выделения, чтобы узнать `DELIMITER`.
4. `split_with` строит `chars: Vec<(usize, char)>` (16 байт на символ) и `u16_at: Vec<u32>` (4 байта на символ) (`split.rs:108-116`). Для ASCII-файла в 200 МБ это около 4 ГБ временной памяти плюс копии текста в `SqlStatement.text`.
5. Здесь расходится: пока это работает, окно не перерисовывается и не отвечает на ввод, остальные IPC-вызовы ждут. На машине с малым запасом памяти процесс может убить ОС.

Та же команда вызывается чаще, чем сказано в отчёте ревью. Кроме Run (`src/features/database/store.ts:2448`), превью консоли зовёт её с полным текстом консоли на каждое перемещение каретки и через 150 мс после паузы в наборе (`src/features/database/console.tsx:163-178`). Без выделения вызывается `statement_at`, а он тоже разбивает весь текст (`split.rs:878-879`). Поэтому большая консоль тормозит не только на запуске, но и при навигации по ней.

Где именно проблема: разбор всего текста идёт синхронно на главном потоке и с памятью, пропорциональной 20 байтам на символ.

## Что меняем

- Делаем `db_statements` асинхронной и выполняем разбор в `spawn_blocking`. Добавляем её в `OFF_MAIN_THREAD` в `src-tauri/tests/blocking_commands.rs`.
- Убираем два вектора на символ: один проход, который ведёт байтовый индекс и смещение UTF-16 по ходу, или считает UTF-16 только на границах statements.

## Не меняется

- Границы statements, правила `DELIMITER`, комментариев и PL/SQL-блоков, координаты в UTF-16 на выходе.
- Сигнатура команды для фронтенда. Вызов из webview и сейчас идёт через `__TAURI_INVOKE` и возвращает Promise (`src/bindings.ts:729`), типы аргументов и результата не меняем.

## Критерий проверки

- `db_statements` в списке `blocking_commands`, тест падает до фикса и проходит после.
- Criterion-бенч в `perf/` на `split` для сгенерированного скрипта в 50 МБ: время и пиковый RSS до и после. Не замеряли.
- Существующие тесты `split.rs` проходят без изменений ожиданий.

## Открытые вопросы

- Для превью консоли стоит ли ещё и ограничить разбор окном вокруг каретки? Это отдельное решение, в этот change не включаем, если не скажете.
- Параллельно идёт change `review-core-sync-commands-main-thread` про синхронные команды на главном потоке. Его содержимое мы не читали (proposal ещё не был написан, когда мы смотрели). Возможно, `db_statements` стоит перенести туда, чтобы не править `OFF_MAIN_THREAD` в двух местах.

## Текст для GitHub issue

Title: Database: `db_statements` splits the whole script on the main thread with ~20 bytes of memory per character

**Summary**

`db_statements` is a sync command, so Tauri runs it on the main thread. Run SQL Script sends the whole file to it, and the console preview sends the whole console text on every caret move and after each typing pause. The splitter allocates a `(usize, char)` and a `u32` per character. A large script freezes the window and can use gigabytes of temporary memory. Confirmed by static review; not measured.

**Mechanism**

1. Run SQL Script calls `dbStatements(id, text, 0, text.length)` with the whole file (`src/features/database/treeActions.ts:345`). The console preview calls it with the full console text on every selection change and 150 ms after typing stops (`src/features/database/console.tsx:163-178`); Run calls it too (`src/features/database/store.ts:2448`).
2. `db_statements` is a sync `#[command]` (`crates/ide-host/src/ops/db.rs:485-500`), adapted as a sync Tauri command (`src-tauri/src/commands/mod.rs:94-105`) — "Tauri runs a sync command on the main thread" (`src-tauri/tests/blocking_commands.rs:1-2`). It is not in `OFF_MAIN_THREAD`.
3. `statements_in` / `statement_at` split the whole text (`crates/ide-db/src/split.rs:878-879, 899-907`; for MySQL also the prefix before the selection).
4. `split_with` builds `Vec<(usize, char)>` (16 B/char) and `Vec<u32>` (4 B/char) (`split.rs:108-116`): ~4 GB of temporary memory for a 200 MB ASCII dump.
5. While it runs the window does not repaint or take input, and other IPC calls wait.

**Expected vs actual**

- Expected: splitting runs off the main thread with memory close to the input size.
- Actual: the main thread is blocked for the whole split; memory is ~20x the text size.

**Proposed fix**

- Make `db_statements` async and run the split in `spawn_blocking`; add it to `OFF_MAIN_THREAD`.
- Replace the two per-char vectors with a single pass that tracks the byte index and UTF-16 offset incrementally, or compute UTF-16 offsets only at statement boundaries.

**How to verify**

- Add `db_statements` to `src-tauri/tests/blocking_commands.rs` (fails before the fix).
- Criterion bench of `split` on a generated 50 MB script: time and peak RSS before/after. Not measured yet.

## Решение

- Решение: берём с поправкой
- Приоритет: P0, сложность L
- Что поправить в proposal перед apply:
  - Разделить на два этапа. Сначала `async` + `blocking` для `db_statements` и защита от накопления устаревших разборов превью (сейчас `run` в `console.tsx` отбрасывает устаревший ответ, но не останавливает вычисление): сложность S, риск низкий. Затем оптимизация парсера `split_with`: риск высокий из-за индексного доступа, диалектов и `DELIMITER`; UTF-16 сохранить.
  - Оптимизацию памяти парсера делать отдельно от срочного переноса команды.
- Порядок и зависимости: перенос команды срочный, первая очередь вместе с `review-data-http-history-main-thread`. Согласовать `src-tauri/tests/blocking_commands.rs` и `commands.snap` с `review-data-http-history-main-thread` и `review-core-sync-commands-main-thread` (в нём перечислена `db_consoles`, но нет `db_statements`). Общий `ops/db.rs` с BLOB из `review-data-minor-fixes`: перенос команды первым. Глобальный асинхронный адаптер расход памяти парсера не решает.
- Не проверено: фактический RSS (оценка около 4 ГБ для двух массивов на файл 200 МБ ASCII).
