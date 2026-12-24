# Не разбирать профили Node по нескольку раз

Тип — мелкое исправление производительности (остался один пункт пакета, номер прежний). Нашли статическим ревью; код читали, ничего не запускали и не замеряли.

## Проблема

2. Профили Node (`.cpuprofile`) разбираются как JSON до трёх раз и все лежат в памяти одновременно.
   1. `collect(CpuProfiles)` читает все `*.cpuprofile` запуска в `texts` (`crates/ide-profiler/src/lib.rs:363-366`).
   2. `texts.iter().any(cpuprofile_runs_code_of)` разбирает файлы в `serde_json::Value`, пока не найдёт подходящий (`lib.rs:367`).
   3. Если нашёл, `texts.retain(cpuprofile_runs_code_of)` разбирает все файлы ещё раз (`lib.rs:368`).
   4. `add_cpuprofile` разбирает каждый оставшийся файл в третий раз (`crates/ide-profiler/src/formats.rs:184-185`).
   5. Каждый вызов `cpuprofile_runs_code_of` ещё и делает `std::fs::canonicalize(root)` (`formats.rs:100`).

   Где именно проблема: npm-скрипт, который запускает несколько процессов Node, даёт несколько профилей по десятки мегабайт, и каждый превращается в полное дерево `Value` два-три раза.

## Что меняем

2. Каждый `.cpuprofile` разбираем один раз (в `Value` или в типизированную структуру только с `nodes`, `samples`, `timeDeltas`, `$vscode`), признак «запускает код из root» считаем по уже разобранному, `root` канонизируем один раз, текст файла отпускаем сразу после разбора.

## Не меняется

Результат разбора профилей и правило отбора: если ни один профиль не содержит код проекта, берём все. Форматы, команды и UI не трогаем.

## Критерий проверки

2. Бенч или тест с замером времени на трёх синтетических профилях по ~30 МБ, до и после; `Profile` совпадает. Не измеряли.

## Открытые вопросы

- Сколько занимает разбор на реальных профилях, не измеряли. Без замера браться не стоит.

## Снято при сверке 2026-12-22

- Пункт 1 (кадры `perf script`): слит в `review-debug-profile-collect-cancel`, там всё равно переписывается `add_perf_script`.
- Пункт 3 (аккумулятор покрытия): не стоит делать. После #10543 на прогон действует лимит `MAX_WORK` в 4 млн единиц (`crates/ide-coverage/src/lib.rs:139`), «миллионы записей» до аккумулятора не доходят. Остаток, навскидку без замера, меньше секунды, а риск испортить учёт веток высокий.
- Пункт 4 (heap-вьюер): не стоит делать. `BiggestObjects.tsx` просит только первые 100 объектов класса, повторных страниц нет; это уже отметили в разделе «Решение» раньше.
- Пункт 5 (rdbg на Windows): не стоит делать. До `kill_tree_of` сессия уже завершает Job и дерево остановки (`crates/ide-dap/src/session.rs:634-641`), а `taskkill_tree_of` без потомков выходит сразу (`crates/ide-core/src/process.rs:577`). Остаётся редкая задержка одного воркера при завершении Ruby-отладки на Windows. На Windows не проверяли.
- Пункт 6 (`framework-modules.txt`): не стоит делать. Потерянная строка стоит одной непредзагруженной PDB до следующего запуска, где модуль запишется снова (`crates/ide-dap/src/dotnet_symbols.rs:280-288`).

## Текст для GitHub issue

### 2

Title: Node CPU profiles are parsed as JSON up to three times each, all held in memory at once

**Summary**

Collecting a Node profile reads every `.cpuprofile` of the run into memory and parses each into a `serde_json::Value` two or three times. Found by code reading; cost not measured.

**Mechanism**

1. `collect(CpuProfiles)` reads all `*.cpuprofile` files into `texts` (`crates/ide-profiler/src/lib.rs:363-366`).
2. `texts.iter().any(cpuprofile_runs_code_of)` parses files until one matches (`lib.rs:367`).
3. If one does, `texts.retain(cpuprofile_runs_code_of)` parses every file again (`lib.rs:368`).
4. `add_cpuprofile` parses each kept file a third time (`crates/ide-profiler/src/formats.rs:184-185`).
5. Each `cpuprofile_runs_code_of` call also runs `std::fs::canonicalize(root)` (`formats.rs:100`).

**Proposed fix**

Parse each file once (into `Value` or a typed struct with only `nodes`, `samples`, `timeDeltas`, `$vscode`), compute "runs code of root" from the parsed value, canonicalize `root` once, and drop each text right after parsing.

**How to verify**

A bench or timed test over three ~30 MB synthetic profiles, before/after, with the same `Profile` output. Not measured.

## Решение

- Решение: берём с поправкой.
- Приоритет: P2, сложность M
- Порядок и зависимости: после `review-debug-profile-collect-cancel` (общие `lib.rs:collect` и `formats.rs`).
- Не проверено: размеры реальных профилей.

Пункты:

- 1, кадры perf: переносим в review-debug-profile-collect-cancel. P2, M. Создание String перед поиском (formats.rs:376-409, tree.rs:47-80); совместить с потоковым парсером, сохранить идентичность кадров (тип, путь, строка).
- 2, Node CPU profiles: берём с поправкой. P2, M. До трёх разборов; не держать все Value одновременно, обрабатывать последовательно, сохранить правило выбора всех профилей, если ни один не содержит код проекта.
- 3, аккумулятор покрытия: берём с поправкой. P2, M, риск высокий для точности. Начать с поиска по &Path; замена всех ключей на (u32,u32) небезопасна (LCOV принимает строковые идентификаторы, Go использует диапазон с колонками).
- 4, heap-вьюер (largest_of): не берём. BiggestObjects.tsx:27-29 запрашивает только первые 100 объектов класса, пагинация HeapDominators.tsx:45 передаёт class_index = null и largest_of не вызывает; LRU с полной сортировкой может увеличить память и задержку первой страницы.
- 5, завершение rdbg: берём с поправкой. P2, M, риск высокий. Перенести блокирующую часть (цепочка event_loop, session_closed, kill_processes, taskkill_tree_of), сохранить порядок уничтожения дерева и родителя и дождаться завершения; отдельная задача с немедленным start_kill создаёт гонку.
- 6, модули .NET: берём с поправкой. P2, S-M. Сериализованная фоновая запись с накоплением и ограничением дублей (dotnet_symbols.rs:249-288), не откладывать всё до конца сессии.

## Итог

Дата: 2026-12-24. Код читали на upstream/main 0fa5739f7, ничего не собирали и не запускали.

Вердикт: не делаем.

Причина: пункт 2 касается нескольких больших профилей Node сразу, замера нет. Данные не теряются.

Что осталось реальным, но не стоит PR:

- Пункт 2: каждый `.cpuprofile` разбирается до трёх раз.
