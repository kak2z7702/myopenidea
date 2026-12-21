# Locate Duplicates держит в памяти весь проект и отдельный Vec на каждое окно токенов

Тип — стабильность. Нашли при статическом ревью main. Структуры видны в коде, объём памяти оценён по коду, не измерен.

## Проблема

1. Пользователь запускает Locate Duplicates по проекту. `find_duplicates` (`crates/ide-analysis/src/duplicates.rs:126-165`) параллельно разбирает на токены все файлы области и собирает их в `Vec<Tokenized>`.
2. Каждый `Tokenized` (`duplicates.rs:93-96`) хранит полную копию текста `text`, массив `tokens` (по 16 байт на токен) и массив `prefix` (по 8 байт на токен). Все они живут одновременно до конца поиска.
3. Затем строится `index: HashMap<u64, Vec<(u32, u32)>>`: одна запись на каждое окно токенов всего проекта (`duplicates.rs:167-175`). Значение каждой записи отдельный `Vec`, то есть одно выделение кучи на каждое различное окно.
4. Здесь расходится: память растёт с размером проекта без какого-либо бюджета. Ограничены только число групп в результате (`MAX_GROUPS` = 500) и размер корзины при сравнении (`MAX_BUCKET` = 64). Для проекта в 5 миллионов токенов по оценке кода получаем от нескольких сотен МБ до более 1 ГБ (слот таблицы, заголовок `Vec` в 24 байта, минимум одно выделение) плюс весь исходный текст.
5. Если процесс IDE убит по нехватке памяти, вместе с ним пропадают и открытые редакторы.
6. Из ограничений есть только токен отмены.

Где именно проблема: индекс окон строится для всего проекта сразу, одним выделением на окно, без бюджета памяти.

## Что меняем

- Сначала считаем токены. Выше лимита отказываем или берём выборку и просим сузить область.
- Заменяем карту на отсортированный `Vec<(хеш окна, файл, позиция)>` и группируем соседние равные хеши: одно выделение, лучше для кэша.
- Не храним `text` в `Tokenized`: тексты нужны только для нескольких файлов отчёта, их можно перечитать.

## Не меняется

- Состав найденных групп и их порядок для проекта, который укладывается в лимит.
- Параметры `min_tokens`, `MAX_BUCKET`, `MAX_GROUPS`, `MAX_FRAGMENT_TEXT`.
- Правило, что файлы разных языков не сравниваются.

## Критерий проверки

- Существующие тесты `duplicates.rs` остаются зелёными и дают тот же набор групп на тех же входах. Не запускали.
- Замер: Locate Duplicates на большом репозитории (например 5000 Java-файлов), пик RSS до и после. Не измеряли.
- Для Java и `pnpm eval` не относится: изменение не в Java-расширении. `cargo test -p ide-analysis` целиком. Не запускали.

## Открытые вопросы

- Какой лимит токенов разумен: нужен замер на реальных проектах, не проверяли.
- Что показывать при отказе: сообщение с просьбой сузить область, или выборка. Текст и поведение решают те, кто отвечает за интерфейс.
- Поможет ли отсортированный вектор по скорости: ожидаем, но не проверяли.

## Решение

- Решение: берём.
- Приоритет P2, сложность M (наша оценка).
- Общие файлы: `crates/ide-analysis/src/duplicates.rs`; его же правит `review-java-structural-search-long-lines` (пункт про `fragment`). Делать подряд.

## Текст для GitHub issue

Title: Locate Duplicates keeps the whole project in memory and allocates a Vec per token window

**Summary**

`find_duplicates` tokenizes every file in scope and keeps all of them (text, tokens, prefix hashes) in memory, then builds a `HashMap` with one separately allocated `Vec` per distinct token window. There is no memory budget, only cancellation. On a large project this can use hundreds of MB to over 1 GB and, if the process is killed for memory, takes the open editors with it. Data structures confirmed by code reading; the size is an estimate, not a measurement.

**Mechanism**

1. `find_duplicates` (`crates/ide-analysis/src/duplicates.rs:126-165`) tokenizes all files in parallel into `Vec<Tokenized>`.
2. Each `Tokenized` (`duplicates.rs:93-96`) holds a full copy of the text, 16 bytes per token and 8 bytes per token of prefix hashes, all alive until the end.
3. `index: HashMap<u64, Vec<(u32, u32)>>` gets one entry per token window of the whole project (`duplicates.rs:167-175`); each value is its own heap allocation.
4. The only bounds are `MAX_GROUPS` (500 in the result) and `MAX_BUCKET` (64 when comparing); memory is not bounded.
5. For about 5 million tokens, estimated from the structure sizes, memory is in the range of several hundred MB to over 1 GB plus all source text.

**Expected vs actual**

- Expected: bounded memory, with a clear message when the scope is too large.
- Actual: memory grows with project size until the process may be killed.

**Proposed fix**

- Count tokens first; above a limit refuse or sample and ask the user to narrow the scope.
- Replace the map with a sorted `Vec<(window_hash, file, pos)>` and group adjacent equal hashes.
- Do not keep `text` in `Tokenized`; reload the few files needed for reported fragments.

**How to verify**

Not measured. Suggested: run Locate Duplicates on a large repository (for example 5000 Java files) and compare peak RSS before and after; existing `duplicates.rs` tests must keep producing the same groups. Nothing was run for this issue.
