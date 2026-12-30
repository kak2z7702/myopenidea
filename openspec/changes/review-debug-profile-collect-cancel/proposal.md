# Сбор профиля: читать вывод perf потоком и не заставлять ждать memray

Тип — стабильность и производительность. Нашли при статическом ревью main, потом измерили: см. «Замер» в конце. Берём потоковое чтение `perf script` и компактную запись memray. Отмену и индикатор без решения мейнтейнера не делаем.

## Проблема

Когда профилированный запуск закончился, IDE запускает внешний конвертер, ждёт его до конца и только потом показывает результат.

1. Программа под профайлером завершилась. UI вызывает `profiler_collect(spec)` (`src/features/profiler/executor.ts:111`), команда отдаёт `ide_profiler::collect` в `blocking(...)` (`src-tauri/src/commands/profiler.rs:162-164`). До ответа UI ничего не показывает: вкладка запуска уже закончилась, окно профайлера ещё не открылось.
2. Для `ProfileSpec::Perf` функция `collect` запускает `perf script -i perf.data` через `Command::output()` (`crates/ide-profiler/src/lib.rs:525-531`) и держит весь текст в памяти. Здесь главная проблема: предела размера нет, а текста много. Минута четырёх потоков дала от 0,4 до 1,7 ГБ, с глубокими стеками rayon в debug-сборке — 9,1 ГБ.
3. Только после этого `add_perf_script` разбирает текст (`lib.rs:538`) и создаёт `String` на каждый кадр каждого сэмпла (`crates/ide-profiler/src/formats.rs:376`).
4. Для `ProfileSpec::Memray` запускается `memray transform csv` (`lib.rs:442-453`). Память тут ни при чём, CSV занимал не больше 0,6 МБ. Проблема во времени: memray записывает каждое выделение, и конвертер потом проигрывает их все. На программах, которые много выделяют, он работает дольше самого запуска.
5. Пользователь закрывает окно или проект. Конвертер об этом не узнаёт и работает до конца: у команды нет `RequestId`, у `collect` нет `CancellationToken`, таймаута нет.

## Что меняем

Две независимые правки, каждая отдельным PR. Сигнатуры `profiler_collect` и `collect`, `src/bindings.ts` и фронтенд не трогаем.

1. Вывод `perf script` читаем по строкам прямо из процесса.
   - `add_perf_script` принимает `BufRead`, каждую строку переводит через `from_utf8_lossy`, чтобы невалидный UTF-8 обрабатывался как сейчас.
   - Кадры ищем по `&str`, `String` создаём только для нового имени. Номера кадрам выдаём в прежнем порядке, от корня стека, иначе `Profile` изменится.
   - stderr читаем в отдельном потоке, иначе `perf` может встать на заполненном канале. Код выхода проверяем после чтения, текст ошибки прежний.
2. memray пишет сжатую запись: `file_format=memray.FileFormat.AGGREGATED_ALLOCATIONS` в `memray_allocations` (`crates/ide-profiler/src/python_profile.py:189`). IDE показывает только выделения на пике памяти, их такая запись хранит. Если установленная memray этого формата не знает, пишем как сейчас.

Не берём:

- Отмену, `RequestId` и опрос процесса через `try_wait()`. Без кнопки в UI отменять некому, а индикатор и кнопка требуют решения мейнтейнера.
- Таймаут. Долгий сбор после длинной записи — нормальная работа, обрывать его нельзя.
- `dotnet-trace convert`: не измеряли.

## Не меняется

Формат `Profile` и результат разбора `perf script` для тех же данных. Частота и вид стеков в `perf record`. Остальные варианты `ProfileSpec`. Команда `profiler_collect`, bindings и внешний вид окна профайлера.

У memray меняется одно: если процесс убит через SIGKILL (второй Stop или программа не завершилась за 3 с после первого), профиля не будет. Сейчас из недописанного файла что-то открывается. cProfile в таком случае тоже ничего не оставляет.

## Критерий проверки

- `Profile` из одного и того же вывода `perf script` побайтно совпадает до и после.
- Пиковая память `collect` на 1,4 ГБ текста не больше 50 МБ, сейчас 1,9 ГБ.
- Тест с фальшивым `perf`, который пишет в stderr больше 64 КБ: `collect` не зависает. Ещё один, где `perf` завершается с ошибкой: текст ошибки прежний.
- Строка с невалидным UTF-8 разбирается как раньше.
- memray: профиль программы с фиксированной работой совпадает с нынешним с точностью до служебных выделений интерпретатора; запуск, остановленный один раз, оставляет профиль; со старой memray запись работает как сейчас.

## Открытые вопросы

- Для мейнтейнера: нужны ли индикатор сбора и кнопка отмены. После двух правок дольше всего ждать придётся сам `perf script`: 5–15 с после минуты записи с perf 7.3.

## Сверка 2026-12-22

Живо, касается записей `perf` на Linux, `memray` и `dotnet-trace`. Сверяли по upstream/main 87f5a2882; замер сделали позже, он в конце.

- Второй конвертер параллельно первому из UI не запустить: сбор вызывается один раз по окончании запуска (`src/features/profiler/executor.ts:111`), повторный вызов есть только для потоков Python-профиля, там конвертера нет (`src/features/profiler/ProfilerView.tsx:522`). Утверждение из текста убрали.
- Команду зовут пять мест: `executor.ts:111`, `cpuProfiles.ts:34`, `:94`, `:115`, `ProfilerView.tsx:522`.
- Одной отмены в бэкенде мало: в UI нет ни индикатора, ни кнопки. Поэтому после замера отмену из этого change убрали.
- Сюда перенесён пункт 1 из `review-debug-minor-fixes`: `add_perf_script` создаёт `String` на каждый кадр каждого сэмпла (`crates/ide-profiler/src/formats.rs:376`), при переходе на потоковое чтение кадры искать по `&str`.

## Текст для GitHub issue

Title: Opening a perf profile buffers the whole `perf script` output (gigabytes for a one-minute multi-threaded run)

**Summary**

After a profiled run on Linux, `collect` runs `perf script` through `Command::output()` and parses the text only when the process has exited. The text has no size limit. One minute of a 4-thread program at the IDE's own settings (`perf record -F 999 -g`) printed 0.4 to 1.7 GB, and 9.1 GB for a debug build with deep rayon stacks. The IDE holds all of it in memory.

**Mechanism**

1. A profiled run ends; the UI calls `profiler_collect(spec)` (`src/features/profiler/executor.ts:111`), which runs `ide_profiler::collect` in `blocking(...)` (`src-tauri/src/commands/profiler.rs:162-164`).
2. For `ProfileSpec::Perf`, `collect` runs `perf script -i perf.data` with `Command::output()` (`crates/ide-profiler/src/lib.rs:525-531`), so the whole text lands in `out.stdout`.
3. `add_perf_script` then parses it (`lib.rs:538`) and allocates a `String` for every frame of every sample (`crates/ide-profiler/src/formats.rs:376`).

**Expected vs actual**

- Expected: memory depends on the size of the call tree, not on the length of the recording.
- Actual: peak RSS follows the text size: 0.6 GB for 407 MB of text, 1.9 GB for 1.4 GB.

**Proposed fix**

Read `perf script` stdout line by line, look frames up by `&str`, and drain stderr on a separate thread. No change to the command, bindings or UI. In a prototype, peak RSS on 1.4 GB of text went from 1.9 GB to 12 MB, our own reading and parsing from 4.3 s to 3.1 s, and the resulting `Profile` was byte-identical.

**How to verify**

- Peak RSS of `collect` with a fake `perf` that prints a large saved output, before and after, with an identical `Profile`.
- Tests: a fake `perf` that fills stderr does not hang `collect`; a failing `perf` reports the same error; invalid UTF-8 is still accepted.

Вторая правка идёт отдельным issue.

Title: Memory profile of an allocation-heavy Python program takes longer to open than the program ran

**Summary**

`python_profile.py` records every allocation, and `memray transform csv` replays all of them after the run. Nothing is shown meanwhile. With memray 1.21.0, a 60 s allocation-heavy run took 87 s to convert, a 20 s log-parsing loop 23 s.

**Proposed fix**

Record with `file_format=memray.FileFormat.AGGREGATED_ALLOCATIONS` when the installed memray has it. The IDE shows only allocations at the memory peak, which this format keeps. Conversion of a 10 s run went from 14.7 s to 0.09 s and the capture from 192 MB to 89 KB. Trade-off: a run ended with SIGKILL leaves no profile; one stopped with SIGINT still does.

## Решение

- Решение после замера: берём часть — потоковое чтение `perf script` и сжатую запись memray. Сюда же вошёл пункт 1 (кадры perf) из review-debug-minor-fixes.
- Профиль memray после SIGKILL теряем ради быстрого сбора, пользователь согласился 2026-12-26. Первый Stop посылает SIGINT, и профиль успевает записаться.
- Приоритет P2 вместо P1, сложность S вместо L: обе правки внутри `crates/ide-profiler`, без IPC и фронтенда.
- Если мейнтейнер захочет индикатор и отмену, это отдельная задача. Для неё понадобятся: `RequestId` во всех пяти местах вызова, `begin_project_request` и `end_request`, `own_group` перед запуском на Unix, отмена при молчащем процессе, проверка токена внутри разбора, регенерация bindings. Скрытие панели отменять сбор не должно.
- Зависимости: `formats.rs`, `lib.rs` и `python_profile.py` в `ide-profiler` параллельно не править. С review-x-usage-previews-whole-files по `src/bindings.ts` больше не пересекаемся.

## Замер

25 декабря 2026, upstream/main b29db1b41. Вывод: берём часть. Память на perf — настоящая проблема, время на memray тоже. Отмену без UI не берём.

Условия:

- Записи perf настоящие: контейнер Linux arm64 в OrbStack, 4 CPU, 4 ГБ, Debian 12 с perf 6.1. Команда та же, что в IDE: `perf record -F 999 -g`, то есть 999 Гц и стеки по frame pointer. Аппаратных счётчиков нет, perf взял `cpu-clock`. Контейнеру понадобилась привилегия `PERFMON`.
- Программа на Rust: строит, пишет и разбирает JSON, ищет регулярным выражением. Release собран с отладочной информацией. Многопоточный вариант — 4 потока, обычные или rayon.
- Те же записи прогнали через perf 7.3 из Debian sid: он показывает встроенные функции отдельными кадрами, и текста выходит больше.
- Наш код мерили на Mac (Apple M4, 32 ГБ), сборка release, вместо `perf` скрипт, который печатает готовый файл.

Сколько текста даёт `perf script`. Колонка «300 с» — пересчёт с 60 с, такие записи не снимали; у одного потока от 10 к 60 с объём вырос в шесть раз. Время ожидания конвертера — медиана из 3, для rayon один прогон.

| Программа | 10 с | 60 с | 300 с, пересчёт | Ждём `perf script` за 60 с |
|---|---|---|---|---|
| Release, 1 поток | 17 МБ | 105 МБ | 0,5 ГБ | 1,0 с |
| Debug, 1 поток | 56 МБ | 333 МБ | 1,7 ГБ | 1,8 с |
| Release, 4 потока | 67 МБ | 407 МБ | 2,0 ГБ | 3,5 с |
| Debug, 4 потока | 241 МБ | 1,4 ГБ | 7,2 ГБ | 7,3 с |
| Release, rayon, 4 потока | 366 МБ | 2,2 ГБ | 11 ГБ | 6,2 с |
| Debug, rayon, 4 потока | 1,5 ГБ | 9,1 ГБ | 46 ГБ | 19 с |
| perf 7.3: release, 1 поток | 55 МБ | 329 МБ | 1,6 ГБ | 4,5 с |
| perf 7.3: release, 4 потока | не снимали | 1,4 ГБ | 7,0 ГБ | 10,6 с |
| perf 7.3: debug, 4 потока | не снимали | 1,7 ГБ | 8,6 ГБ | 14,5 с |

У rayon в debug-сборке стеки глубокие, в среднем больше ста кадров, поэтому это верхняя граница, а не обычный случай.

Чтение и разбор в `collect` без работы самого `perf`, медиана (максимум), n=5 для первых трёх строк и n=3 для остальных:

| Текст | Время сейчас | Время с прототипом | Пик RSS сейчас | Пик RSS с прототипом |
|---|---|---|---|---|
| 105 МБ, release, 1 поток, 60 с | 0,40 с (0,41) | 0,29 с (0,29) | 136 МБ (168) | 4 МБ (4) |
| 333 МБ, debug, 1 поток, 60 с | 1,02 с (1,04) | 0,75 с (0,75) | 580 МБ (582) | 8 МБ (9) |
| 407 МБ, release, 4 потока, 60 с | 1,39 с (1,40) | 0,99 с (1,00) | 648 МБ (648) | 4 МБ (4) |
| 1,4 ГБ, perf 7.3, release, 4 потока, 60 с | 4,38 с (4,48) | 3,24 с (3,24) | 1849 МБ (1850) | 9 МБ (9) |
| 1,4 ГБ, debug, 4 потока, 60 с | 4,32 с (4,35) | 3,12 с (3,12) | 1902 МБ (1903) | 12 МБ (12) |
| 1,5 ГБ, debug, rayon, 10 с | 3,57 с (3,58) | 2,46 с (2,49) | 2075 МБ (2077) | 104 МБ (113) |

- Итоговый `Profile` в JSON побайтно совпал на пяти наборах из этой таблицы, кроме 407 МБ: его не сравнивали.
- Больше 1,5 ГБ текста не подавали. Для 9,1 ГБ пересчёт даёт около 12 ГБ памяти.
- Сейчас ожидание и разбор складываются: для минуты четырёх потоков это 5–20 с, для rayon в debug около 40 с. При потоковом чтении разбор идёт одновременно с `perf`, поэтому ждать останется примерно столько, сколько работает он сам. Вместе с настоящим `perf` прототип не запускали.

memray 1.21.0, Python 3.11, тот же контейнер, запуск через `python_profile.py`, настройки как в IDE (`trace_python_allocators=True`):

| Программа | Запись | CSV | Ждём `transform` сейчас | Со сжатой записью |
|---|---|---|---|---|
| Строит и разбирает JSON, 10 с | 192 МБ | 0,6 МБ | 14,7 с (14,8), n=3 | 0,09 с (0,09), n=3 |
| Она же, 60 с | 1,2 ГБ | 0,6 МБ | 87 с, n=1 | не снимали |
| Разбирает лог в цикле, 20 с | 7,9 МБ | 15 КБ | 23,4–23,6 с, n=2 | 0,07–0,08 с, n=2 |
| Почти всё время спит, 20 с | 0,2 МБ | 15 КБ | 0,6 с, n=2 | не снимали |

На программе с фиксированным числом шагов сжатая запись дала тот же профиль с разницей 0,4%: почти всё это служебные выделения при импорте. Время работы программы не изменилось (4,4 и 4,5 с), её память выросла с 36 до 53 МБ. После SIGINT профиль записывается, после SIGKILL файл пустой. В списке изменений memray сжатая запись появилась в версии, следующей за 1.6.0, сами старые версии не запускали.

С прототипом потокового чтения 79 тестов библиотеки `ide-profiler` прошли. Тест `jfr_dump` упал и с прототипом, и на чистом коде: на этой машине нет Java.

Не проверяли:

- само приложение: поведение UI и закрытие проекта прочитали в коде;
- `dotnet-trace`;
- x86-64, аппаратные счётчики и записи на 300 с;
- программы не на Rust, например C++ или Go, и настоящие проекты пользователей;
- линт и тесты остального репозитория с прототипом.

## Замер memray 2026-12-29

Linux x86-64, 4 ядра, memray 1.21.0, Python 3.11, main 2b2847d3. Поправки к тексту выше:

- Программа под сжатой записью работает медленнее: JSON 3,3 → 4,3 с, он же со 139 МБ в памяти 2,8 → 4,5 с, разбор лога 1,6 → 1,8 с. Прежний вывод «время работы не изменилось» (arm64) здесь не подтвердился. Запуск вместе с открытием всё равно короче: 5,7 → 4,4, 7,6 → 4,6 и 3,4 → 1,8 с.
- Памяти программе нужно больше: 41 → 67 и 175 → 419 МБ.
- Профиль пропадает не только после SIGKILL, но и при любом резком конце: нехватка памяти, падение, SIGTERM без обработчика, `os._exit`, `exec`. Раньше открывался профиль из недописанного файла.
- Первый Stop сам программу через 3 с не убивает, это делает только второй Stop (`crates/ide-run/src/process.rs`).
