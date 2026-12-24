# Сделать сбор профиля отменяемым и не держать весь вывод конвертеров в памяти

Тип — стабильность и производительность. Находка статического ревью; код читали, не запускали, память и время не замеряли.

## Проблема

Когда профилированный запуск закончился, IDE открывает результат: запускает внешние конвертеры и читает весь их вывод в память. Остановить это нельзя.

1. Запуск под профайлером завершился. UI вызывает `profiler_collect(spec)` (`src-tauri/src/commands/profiler.rs:162-164`), команда отдаёт `ide_profiler::collect` в `blocking(...)`. У команды нет `RequestId`, а у `collect` (`crates/ide-profiler/src/lib.rs:359`) нет `CancellationToken`.
2. Для `ProfileSpec::Perf` функция `collect` запускает `perf script -i perf.data` через `Command::output()` (`lib.rs:525-531`). Весь текстовый вывод попадает в `out.stdout`; потом `String::from_utf8_lossy` может скопировать его ещё раз (если в выводе есть невалидный UTF-8), и только после этого `add_perf_script` его разбирает (`lib.rs:538`). Для минутной записи `perf record -g` это навскидку сотни мегабайт текста; не замеряли.
3. Для `ProfileSpec::Memray` так же через `.output()` запускается `memray transform csv` (`lib.rs:442-453`), затем CSV читается в память целиком (`lib.rs:460`). Для `ProfileSpec::Speedscope` без готового файла так же запускается `dotnet-trace convert` (`convert_nettrace`, `lib.rs:231-247`). Таймаута нет ни у одного.
4. Пользователь закрывает проект или просто не хочет ждать. Здесь расходится: отменить запрос нечем, конвертер работает до конца и держит блокирующий поток. Пока идёт сбор, UI ничего не показывает.

Где именно проблема: долгая и тяжёлая по памяти работа идёт без `CancellationToken`, хотя правила репо требуют его для долгой работы.

## Что меняем

- Даём `profiler_collect` параметр `RequestId` и оборачиваем его в `begin_project_request` / `end_request`, как уже сделано у `dotnet_counters` (`src-tauri/src/commands/profiler.rs:105-125`). Токен передаём в `collect`.
- Конвертеры запускаем через `spawn()` и опрашиваем `try_wait()`; при отмене вызываем `kill_tree`. Образец уже есть — `dotnet_diag::wait` (`crates/ide-profiler/src/dotnet_diag.rs:406-420`).
- Вывод `perf script` читаем потоком (`BufRead::lines`) и скармливаем разбору по частям, а не копим целиком. Для этого `add_perf_script` придётся научить принимать строки по одной.

## Не меняется

Формат `Profile` и результат разбора для тех же входных данных. Остальные варианты `ProfileSpec` (cpuprofile, folded) работают как раньше, кроме того, что тоже получают токен. Внешний вид окна профайлера не меняем.

## Критерий проверки

- Тест с фальшивым `perf`, который печатает бесконечно: после отмены токена `collect` возвращает `cancelled` за короткое время, дочерний процесс убит.
- Пиковый RSS `collect` на большом `perf.data` до и после — замер нужно сделать при взятии в работу; сейчас не измеряли.
- Профиль, собранный из одного и того же `perf.data`, совпадает до и после.

## Открытые вопросы

- Меняется сигнатура команды, значит, нужен `pnpm gen:bindings` и правка вызова во фронтенде. Где UI вызывает `profiler_collect` и как он отменяет запрос при закрытии окна, мы не смотрели.
- Нужен ли таймаут сверх отмены, и какой — не решали.
- Объём вывода `perf script` на реальной записи не измеряли.

## Сверка 2026-12-22

Живо, польза низкая или средняя: касается записей `perf` на Linux, `memray` и `dotnet-trace`. Сверяли по upstream/main 87f5a2882, не замеряли.

- Второй конвертер параллельно первому из UI не запустить: сбор вызывается один раз по окончании запуска (`src/features/profiler/executor.ts:111`), повторный вызов есть только для потоков Python-профиля, там конвертера нет (`src/features/profiler/ProfilerView.tsx:522`). Утверждение из текста убрали.
- Команду зовут пять мест: `executor.ts:111`, `cpuProfiles.ts:34`, `:94`, `:115`, `ProfilerView.tsx:522`.
- Одной отмены в бэкенде мало: в UI нет ни индикатора, ни кнопки. Без задачи с кнопкой отмены в строке состояния пользователь ничего не выиграет.
- Сюда перенесён пункт 1 из `review-debug-minor-fixes`: `add_perf_script` создаёт `String` на каждый кадр каждого сэмпла (`crates/ide-profiler/src/formats.rs:376`), при переходе на потоковое чтение кадры искать по `&str`.

## Текст для GitHub issue

Title: Profile collection cannot be cancelled and buffers the whole external converter output

**Summary**

Opening the result of a profiled run starts external converters (`perf script`, `memray transform csv`, `dotnet-trace convert`) and reads their whole output into memory, with no way to cancel and no timeout. Found by code reading; memory and time not measured.

**Mechanism**

1. A profiled run ends; the UI calls `profiler_collect(spec)` (`src-tauri/src/commands/profiler.rs:162-164`), which runs `ide_profiler::collect` in `blocking(...)`. The command takes no `RequestId`, and `collect` (`crates/ide-profiler/src/lib.rs:359`) takes no `CancellationToken`.
2. For `ProfileSpec::Perf`, `collect` runs `perf script -i perf.data` with `Command::output()` (`lib.rs:525-531`). The whole text output lands in `out.stdout`; `String::from_utf8_lossy` may copy it again before `add_perf_script` parses it (`lib.rs:538`). A minute of `perf record -g` can plausibly produce hundreds of MB of text (not measured).
3. For `ProfileSpec::Memray`, `memray transform csv` runs the same way (`lib.rs:442-453`) and the CSV is then read whole (`lib.rs:460`); for `ProfileSpec::Speedscope` without a converted file, `dotnet-trace convert` runs via `.output()` (`convert_nettrace`, `lib.rs:231-247`). None has a timeout.
4. Closing the tool window or the project does not stop the converter; the blocking thread stays busy until it exits. Opening the profile again starts a second converter in parallel.

**Expected vs actual**

- Expected: long work is cancellable (the repo rule: long work honours `CancellationToken`), and large converter output is parsed as a stream.
- Actual: no cancellation, no timeout, the whole output is buffered (possibly twice).

**Proposed fix**

- Give `profiler_collect` a `RequestId` and use `begin_project_request` / `end_request`, as `dotnet_counters` already does (`src-tauri/src/commands/profiler.rs:105-125`); pass the token into `collect`.
- Spawn the converters with `spawn()` + polling `try_wait()` and `kill_tree` on cancel, following `dotnet_diag::wait` (`crates/ide-profiler/src/dotnet_diag.rs:406-420`).
- Read `perf script` stdout as a stream (`BufRead::lines`) and feed the parser incrementally.

**How to verify**

- A test with a fake `perf` that prints forever: `collect` returns `cancelled` shortly after the token is cancelled, and the child is gone.
- Peak RSS of `collect` on a large `perf.data` before/after (not measured yet), with identical resulting `Profile`.
- Changing the command signature requires `pnpm gen:bindings` and a frontend update; the frontend side has not been reviewed.

## Решение

- Решение: берём с поправкой; сюда переносится пункт 1 (кадры perf) из review-debug-minor-fixes
- Приоритет: P1, сложность L
- Что поправить в proposal перед apply: повторное открытие того же конвертера через UI не подтверждено, смягчить; переключение Python-потоков лишь игнорирует устаревший результат. Обязательны RequestId во всех четырёх местах вызова, begin_project_request и end_request, cancel_request, проверки токена внутри парсинга; для Unix own_group перед spawn; чтение stdout и stderr одновременно с контролем отмены, включая молчащий процесс; сохранить обработку невалидного UTF-8. Скрытие панели не должно автоматически отменять сбор (executor.ts:111 открывает её после получения результата). Для Memray отдельно ограничить память CSV. Сохранить `#[desktop_command(trust = trusted)]`, IdeResult, генерацию bindings; при смене сигнатуры collect прогнать все тесты крейта.
- Порядок и зависимости: вторая очередь группы, один владелец formats.rs:add_perf_script, tree.rs, lib.rs:collect с пунктами 1 и 2 debug-minor. Можно параллельно с review-x-usage-previews-whole-files; после слияния IPC-изменений src/bindings.ts перегенерировать, не править руками. Согласовать с review-run-minor-fixes п.7 (отмена, внешние процессы, own_group).
- Не проверено: таймауты, RSS и завершение процессов.
