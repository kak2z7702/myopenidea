# Мелкие правки отладчика, профайлера, покрытия и heap-вьюера по итогам ревью

Тип — пакет мелких исправлений производительности и стабильности. Все пункты найдены статическим ревью; код читали, ничего не запускали и не замеряли. Каждый пункт можно взять и завести отдельно.

## Проблема

1. Разбор `perf script` создаёт `String` на каждый кадр каждого сэмпла.
   1. `add_perf_script` (`crates/ide-profiler/src/formats.rs:376-409`) на каждую строку кадра делает `FrameKey::named(sym)`, то есть новую `String` (`formats.rs:406`).
   2. `TreeBuilder::add_stack` (`crates/ide-profiler/src/tree.rs:73-80`) отдаёт ключ в `frame()` (`tree.rs:47-55`), который хеширует имя и путь целиком, находит id и выбрасывает ключ.
   3. Здесь расходится: различных кадров мало, а аллокаций и полных хешей — по числу сэмплов, умноженному на глубину стека. Для нативного профиля это навскидку десятки миллионов.
   4. `add_folded` (`formats.rs:48-63`) идёт тем же путём через `folded_frame` (`formats.rs:12-37`) и для py-spy ещё склеивает `PathBuf`, но в folded-файле одна строка на уникальный стек, так что там эффект меньше.

   Где именно проблема: ключ кадра каждый раз собирается и хешируется заново как владеющее значение.

2. Профили Node (`.cpuprofile`) разбираются как JSON до трёх раз и все лежат в памяти одновременно.
   1. `collect(CpuProfiles)` читает все `*.cpuprofile` запуска в `texts` (`crates/ide-profiler/src/lib.rs:244-248`).
   2. `texts.iter().any(cpuprofile_runs_code_of)` разбирает файлы в `serde_json::Value`, пока не найдёт подходящий (`lib.rs:249`).
   3. Если нашёл, `texts.retain(cpuprofile_runs_code_of)` разбирает все файлы ещё раз (`lib.rs:250`).
   4. `add_cpuprofile` разбирает каждый оставшийся файл в третий раз (`crates/ide-profiler/src/formats.rs:184-185`).
   5. Каждый вызов `cpuprofile_runs_code_of` ещё и делает `std::fs::canonicalize(root)` (`formats.rs:100`).

   Где именно проблема: npm-скрипт, который запускает несколько процессов Node, даёт несколько профилей по десятки мегабайт, и каждый превращается в полное дерево `Value` два-три раза.

3. Аккумулятор покрытия выделяет `PathBuf` на каждую запись строки и ветки.
   1. `Accumulator::line`, `branch` и `file` вызывают `self.files.entry(file.to_path_buf())` (`crates/ide-coverage/src/lib.rs:152-167`) — аллокация полного пути на каждую запись, даже если файл уже в карте.
   2. Карта — `BTreeMap<PathBuf, _>` (`lib.rs:140`), поиск сравнивает пути покомпонентно, O(log файлов) таких сравнений на запись.
   3. Ключи веток — форматированные строки: `format!("{block}:{branch}")` в lcov (`crates/ide-coverage/src/lcov.rs:50`), `i.to_string()` в JaCoCo и Cobertura, `range.to_owned()` на каждую строку Go-блока (`crates/ide-coverage/src/goprofile.rs:52`).
   4. Go-профили с `-coverpkg=./...` повторяют каждый блок для каждого тестового пакета, так что средний модуль даёт навскидку миллионы записей.

   Где именно проблема: файл ищется заново по владеющему пути на каждую запись.

4. В heap-вьюере каждая страница объектов класса проходит по всем объектам дампа.
   1. Пользователь выбирает класс в снимке кучи; UI вызывает `debug_heap_dominators(parent: None, class_index: Some(c), offset, limit)` (`crates/ide-host/src/ops/heap.rs:310-321`).
   2. `dominated` уходит в `largest_of` (`crates/ide-heap/src/index/queries.rs:75`).
   3. `largest_of` (`queries.rs:137-163`) проходит `0..self.root()`, то есть все объекты дампа, и держит топ `offset + limit` в двоичной куче.
   4. Здесь расходится: следующая страница при прокрутке повторяет полный проход с большим `keep`. На дампе в 50–100 млн объектов каждая страница — линейный проход по `types`, `idom` и `retained`.

   Где именно проблема: порядок объектов класса пересчитывается с нуля на каждый запрос страницы.

5. Завершение сессии rdbg на Windows блокирует поток Tokio на секунды.
   1. Сессия отладки Ruby (rdbg) закончилась. Асинхронная задача `event_loop` (`crates/ide-dap/src/session.rs:852`) вызывает `mgr.session_closed(&session)` (`session.rs:873`), та синхронно вызывает `kill_processes()` (`crates/ide-dap/src/lib.rs:1786-1787`).
   2. Для `rdbg` `kill_processes` вызывает `ide_core::process::kill_tree_of(pid)` (`session.rs:617-622`).
   3. На Windows `kill_tree_of` (`crates/ide-core/src/process.rs:345-357`) идёт в `taskkill_tree_of` (`process.rs:489-509`): снимок процессов, дочерний `taskkill /T /F` с ожиданием `.status()` (в коде замечено ~0,7 с на запуск) и `wait_all(&started, TREE_EXIT_WAIT)`, где `TREE_EXIT_WAIT` — 5 с (`process.rs:482`).
   4. Здесь расходится: всё это идёт на рабочем потоке Tokio, и пока оно длится, поток не обслуживает другие задачи (чтение DAP других сессий, трафик LSP). То же в ветке ошибки подключения в `spawn_adapter` (`crates/ide-dap/src/adapter.rs:887-891`).
   5. Если программа не запускала дочерних процессов, `taskkill_tree_of` возвращается сразу; задержка есть, только когда дерево непустое.

   Где именно проблема: блокирующее управление процессами на асинхронном потоке, хотя правила репо требуют `spawn_blocking` для долгой работы.

6. `remember_framework_module` делает чтение-изменение-запись файла на цикле событий DAP и теряет строки между сессиями.
   1. netcoredbg присылает событие `module` на каждую загруженную сборку; `on_event` прямо в цикле событий сессии вызывает `dotnet_symbols::on_module_event` (`crates/ide-dap/src/session.rs:960`, функция — `crates/ide-dap/src/dotnet_symbols.rs:249-270`).
   2. Для фреймворковой сборки без символов (при включённых внешних исходниках) `remember_framework_module` (`dotnet_symbols.rs:280-288`) читает `framework-modules.txt` целиком, проверяет имя и перезаписывает весь файл с добавленной строкой. Это синхронный файловый ввод-вывод в асинхронной задаче, по разу на сборку (на старте .NET их десятки).
   3. Две .NET-сессии стартуют одновременно (составной запуск или тесты плюс приложение). Обе читают одно старое содержимое и пишут `старое + своё имя`. Здесь расходится: поздняя запись затирает строку ранней.
   4. Предзагрузка PDB к следующему запуску (`dotnet_symbols.rs:449-452`) этот модуль не видит. Кроме того, `fs::write` сначала обрезает файл, поэтому одновременный читатель может увидеть его пустым.

   Где именно проблема: неатомарная перезапись общего файла из нескольких сессий без блокировки.

## Что меняем

1. Кадры `perf script` ищем по заимствованному `&str` и выделяем память только под новый кадр (интернер по срезу символа). Для py-spy кэшируем `сырой текст кадра → id кадра`.
2. Каждый `.cpuprofile` разбираем один раз (в `Value` или в типизированную структуру только с `nodes`, `samples`, `timeDeltas`, `$vscode`), признак «запускает код из root» считаем по уже разобранному, `root` канонизируем один раз, текст файла отпускаем сразу после разбора.
3. Файл в аккумуляторе разрешаем один раз на `SF:` / `<class>` / блок и держим ручку (индекс в `Vec` карт по файлам или `get_mut` по `&Path` до `entry`). Ключи веток делаем целочисленными (`(u32, u32)`) вместо строк.
4. При первом запросе класса собираем его объекты, отсортированные по retained size, и кэшируем на снимок (ограниченный LRU). Страницы отдаём срезами.
5. В `kill_processes` уносим убийство дерева rdbg в `tokio::task::spawn_blocking` (или `std::thread`), `start_kill` самого адаптера оставляем синхронным. То же в ветке ошибки подключения в `spawn_adapter`.
6. Имена копим в `DotnetState` за сессию и дописываем одним `spawn_blocking` в конце сессии; файл открываем на дозапись (`O_APPEND`), дубли убираем при чтении.

## Не меняется

Результаты разбора профилей и отчётов покрытия, строки heap-вьюера и их порядок, состав списка модулей для предзагрузки PDB. Форматы, команды и UI не трогаем.

## Критерий проверки

1. Criterion-бенч в `pnpm perf:rust` на синтетическом `perf script` в 1 млн сэмплов, до и после; `Profile` совпадает. Бенчей у `ide-profiler` сейчас нет, придётся завести. Не измеряли.
2. Бенч или тест с замером времени на трёх синтетических профилях по ~30 МБ, до и после; `Profile` совпадает. Не измеряли.
3. Criterion-бенч разбора синтетического Go-профиля в 1 млн строк и lcov в 200 тыс. строк, до и после; `CoverageSuite` совпадает. Не измеряли.
4. Время `dominated(None, Some(c), offset, 100)` для offset 0, 1000, 10000 на большом дампе (подойдёт `crates/ide-heap/benches/heap.rs`), до и после; строки совпадают. Не измеряли.
5. На Windows остановить rdbg-сессию, программа которой запустила дочерние процессы, и замерить tracing-спаном, сколько `session_closed` держит поток, до и после. Не запускали на Windows.
6. Тест: `remember_framework_module` из двух потоков с разными именами, обе строки в файле. Не запускали.

## Открытые вопросы

- Пункт 4: сколько памяти допустимо на кэш объектов класса для дампа на 100 млн объектов и какой размер LRU брать — не решали.
- Пункт 5: на Windows сессия может уже убить дерево через Job (`session.rs:610-612`) до `kill_tree_of`; тогда `descendants` пуст и задержки нет. Как часто так бывает для rdbg, не проверяли.
- Пункт 6: какую часть затирания мы видим на практике, не проверяли; вывод по коду.

## Текст для GitHub issue

### 1

Title: `perf script` parsing allocates and hashes an owned frame key for every frame of every sample

**Summary**

`add_perf_script` builds a new `String`-backed `FrameKey` for each frame line of each sample and hashes it in full to find the frame id, then drops it. The set of distinct frames is small, so almost all of this work is wasted. Found by code reading; cost not measured.

**Mechanism**

1. `add_perf_script` (`crates/ide-profiler/src/formats.rs:376-409`) calls `FrameKey::named(sym)` for every frame line (`formats.rs:406`).
2. `TreeBuilder::add_stack` (`crates/ide-profiler/src/tree.rs:73-80`) passes each owned key to `frame()` (`tree.rs:47-55`), which hashes name and optional path to look up the id.
3. A native profile has on the order of millions of samples × 20–60 frames, i.e. tens of millions of short-lived allocations and full-key hashes (estimate, not measured).
4. `add_folded` (`formats.rs:48-63`) goes the same way via `folded_frame` (`formats.rs:12-37`), plus a `PathBuf` join for py-spy frames; folded input has one line per unique stack, so the impact there is smaller.

**Proposed fix**

Look frames up by borrowed `&str` and allocate only for a new frame (a small interner keyed by the symbol slice); for py-spy frames cache `raw text -> frame id`.

**How to verify**

Add a criterion bench to `pnpm perf:rust` over a synthetic 1M-sample `perf script` text (`ide-profiler` has no benches yet); compare before/after and assert the resulting `Profile` is equal. Not measured.

### 2

Title: Node CPU profiles are parsed as JSON up to three times each, all held in memory at once

**Summary**

Collecting a Node profile reads every `.cpuprofile` of the run into memory and parses each into a `serde_json::Value` two or three times. Found by code reading; cost not measured.

**Mechanism**

1. `collect(CpuProfiles)` reads all `*.cpuprofile` files into `texts` (`crates/ide-profiler/src/lib.rs:244-248`).
2. `texts.iter().any(cpuprofile_runs_code_of)` parses files until one matches (`lib.rs:249`).
3. If one does, `texts.retain(cpuprofile_runs_code_of)` parses every file again (`lib.rs:250`).
4. `add_cpuprofile` parses each kept file a third time (`crates/ide-profiler/src/formats.rs:184-185`).
5. Each `cpuprofile_runs_code_of` call also runs `std::fs::canonicalize(root)` (`formats.rs:100`).

**Proposed fix**

Parse each file once (into `Value` or a typed struct with only `nodes`, `samples`, `timeDeltas`, `$vscode`), compute "runs code of root" from the parsed value, canonicalize `root` once, and drop each text right after parsing.

**How to verify**

A bench or timed test over three ~30 MB synthetic profiles, before/after, with the same `Profile` output. Not measured.

### 3

Title: Coverage accumulator allocates a PathBuf and a String key for every line and branch record

**Summary**

Every coverage record looks its file up by a freshly allocated `PathBuf` in a `BTreeMap<PathBuf, _>`, and branch keys are formatted strings. Large Go and lcov reports produce millions of such records. Found by code reading; cost not measured.

**Mechanism**

1. `Accumulator::line`, `branch` and `file` call `self.files.entry(file.to_path_buf())` (`crates/ide-coverage/src/lib.rs:152-167`): one path allocation per record, even when the file is already present.
2. The map is a `BTreeMap<PathBuf, _>` (`lib.rs:140`), so each lookup does O(log files) component-wise path comparisons.
3. Branch keys are `String`s: `format!("{block}:{branch}")` in lcov (`crates/ide-coverage/src/lcov.rs:50`), `i.to_string()` in JaCoCo/Cobertura, `range.to_owned()` per line of a Go block (`crates/ide-coverage/src/goprofile.rs:52`).
4. Go profiles built with `-coverpkg=./...` repeat each block per test package, multiplying the record count.

**Proposed fix**

Resolve the file once per `SF:` / `<class>` / block and keep a handle (an index into a `Vec` of per-file maps, or `get_mut` with a borrowed `&Path` before falling back to `entry`); use integer branch keys (`(u32, u32)`).

**How to verify**

Criterion bench parsing a synthetic 1M-line Go profile and a 200k-line lcov, before/after, with an identical `CoverageSuite`. Not measured.

### 4

Title: Heap view: every page of a class's instances scans all objects of the dump

**Summary**

Listing the instances of a class in the heap snapshot view re-scans every object of the dump for each page request. Found by code reading; cost not measured.

**Mechanism**

1. Selecting a class calls `debug_heap_dominators(parent: None, class_index: Some(c), offset, limit)` (`crates/ide-host/src/ops/heap.rs:310-321`).
2. `dominated` dispatches to `largest_of` (`crates/ide-heap/src/index/queries.rs:75`).
3. `largest_of` (`queries.rs:137-163`) walks `0..self.root()` (all objects) keeping the top `offset + limit` in a binary heap.
4. Scrolling to the next page repeats the full walk with a larger `keep`. On a 50–100 M object dump each page is a linear pass over `types`, `idom` and `retained`.

**Proposed fix**

On the first request for a class, collect its objects sorted by retained size and cache them per snapshot (bounded LRU); serve pages by slicing.

**How to verify**

Time `dominated(None, Some(c), offset, 100)` for offsets 0, 1000, 10000 on a large dump (`crates/ide-heap/benches/heap.rs` can host it), before/after; same rows. Not measured. The memory budget for the cache is an open question.

### 5

Title: Ending an rdbg debug session on Windows can block a Tokio worker for seconds

**Summary**

When an rdbg (Ruby) session ends, the process-tree kill on Windows (`taskkill /T /F` plus up to 5 s of waiting) runs synchronously on an async task. Found by code reading; not run on Windows.

**Mechanism**

1. `event_loop` (`crates/ide-dap/src/session.rs:852`, an async task) calls `mgr.session_closed(&session)` (`session.rs:873`), which calls `kill_processes()` synchronously (`crates/ide-dap/src/lib.rs:1786-1787`).
2. For `rdbg`, `kill_processes` calls `ide_core::process::kill_tree_of(pid)` (`session.rs:617-622`).
3. On Windows `kill_tree_of` (`crates/ide-core/src/process.rs:345-357`) runs `taskkill_tree_of` (`process.rs:489-509`): a process snapshot, a `taskkill /T /F` child waited with `.status()` (the code notes ~0.7 s per spawn), then `wait_all(&started, TREE_EXIT_WAIT)` with `TREE_EXIT_WAIT = 5 s` (`process.rs:482`).
4. Meanwhile that Tokio worker serves nothing else. The connect-failure branch of `spawn_adapter` (`crates/ide-dap/src/adapter.rs:887-891`) does the same.
5. If the program started no children, `taskkill_tree_of` returns immediately, so the delay only happens with a non-empty tree.

**Proposed fix**

Move the rdbg tree kill into `tokio::task::spawn_blocking` (or a plain thread), keeping `start_kill` of the adapter synchronous; same in the connect-failure branch.

**How to verify**

On Windows, stop an rdbg session whose program started child processes and record (tracing span) how long `session_closed` holds the worker, before/after. Not measured.

### 6

Title: `remember_framework_module` rewrites a shared file on the DAP event loop and loses entries between concurrent .NET sessions

**Summary**

Each framework module without symbols is recorded by reading `framework-modules.txt` and rewriting it whole, synchronously, on the session's async event loop. Two sessions starting together can overwrite each other's lines. Found by code reading; not reproduced.

**Mechanism**

1. netcoredbg sends a `module` event per loaded assembly; `on_event` calls `dotnet_symbols::on_module_event` inline (`crates/ide-dap/src/session.rs:960`; function at `crates/ide-dap/src/dotnet_symbols.rs:249-270`).
2. For a framework module without symbols (with external sources enabled), `remember_framework_module` (`dotnet_symbols.rs:280-288`) reads the file, checks the name and rewrites the whole file with the name appended: synchronous file I/O on an async task, once per such module (dozens at .NET startup).
3. Two .NET sessions starting together (compound launch, or tests plus app) both read the same old content and each writes `old + its name`; the later write drops the other's line.
4. The PDB prefetch for the next launch (`dotnet_symbols.rs:449-452`) then misses that module. `fs::write` also truncates first, so a concurrent reader can see an empty file.

**Proposed fix**

Collect names in `DotnetState` during the session and append them in one `spawn_blocking` write at session end, opening the file in append mode (`O_APPEND`); dedupe on read.

**How to verify**

A test calling `remember_framework_module` from two threads with different names, asserting both lines are present. Not run.

## Решение

- Решение: берём с поправкой. При apply разбить на отдельные PR по пунктам (шесть независимых проблем в одном PR противоречат правилу об одной проблеме на PR).
- Приоритет: P2, сложность L суммарно
- Что поправить в proposal перед apply: исключить пункт 4 (heap-вьюер, ide-heap/src/index/queries.rs) целиком; пункт 1 перенести в review-debug-profile-collect-cancel.
- Порядок и зависимости: пункт 2 после review-debug-profile-collect-cancel (общие lib.rs:collect и formats.rs); пункт 3 после review-debug-coverage-import-unbounded-ranges (Accumulator и парсеры); пункт 5, затем пункт 6 (общий session.rs и жизненный цикл завершения сессии).
- Не проверено: размеры реальных профилей, выигрыш от интернирования, поведение Windows Job при завершении rdbg, частота гонки .NET.

Пункты:

- 1, кадры perf: переносим в review-debug-profile-collect-cancel. P2, M. Создание String перед поиском (formats.rs:376-409, tree.rs:47-80); совместить с потоковым парсером, сохранить идентичность кадров (тип, путь, строка).
- 2, Node CPU profiles: берём с поправкой. P2, M. До трёх разборов; не держать все Value одновременно, обрабатывать последовательно, сохранить правило выбора всех профилей, если ни один не содержит код проекта.
- 3, аккумулятор покрытия: берём с поправкой. P2, M, риск высокий для точности. Начать с поиска по &Path; замена всех ключей на (u32,u32) небезопасна (LCOV принимает строковые идентификаторы, Go использует диапазон с колонками).
- 4, heap-вьюер (largest_of): не берём. BiggestObjects.tsx:27-29 запрашивает только первые 100 объектов класса, пагинация HeapDominators.tsx:45 передаёт class_index = null и largest_of не вызывает; LRU с полной сортировкой может увеличить память и задержку первой страницы.
- 5, завершение rdbg: берём с поправкой. P2, M, риск высокий. Перенести блокирующую часть (цепочка event_loop, session_closed, kill_processes, taskkill_tree_of), сохранить порядок уничтожения дерева и родителя и дождаться завершения; отдельная задача с немедленным start_kill создаёт гонку.
- 6, модули .NET: берём с поправкой. P2, S-M. Сериализованная фоновая запись с накоплением и ограничением дублей (dotnet_symbols.rs:249-288), не откладывать всё до конца сессии.
