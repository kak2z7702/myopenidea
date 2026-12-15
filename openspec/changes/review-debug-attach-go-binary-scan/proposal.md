# Не читать до 96 МБ каждого бинарника при обновлении списка Attach to Process

Тип — производительность. Находка статического ревью: схема чтения подтверждена по коду, влияние на задержку открытия списка не замеряли.

## Проблема

1. Пользователь открывает Attach to Process или обновляет список. Команда `debug_attachable_processes` запускает `attach::attachable_processes` на блокирующем потоке (`crates/ide-host/src/ops/debug.rs:991-992`). Та же проверка идёт в `attachable_descendants` (`crates/ide-dap/src/attach.rs:411-425`), её вызывает плагинное исполнение (`crates/ide-host/src/plugins/execution.rs:1181`).
2. `attachable_processes` (`attach.rs:400-407`) берёт процессы из `ps -x` (`attach.rs:203-221`) и для каждого, кто не java, node, python или dotnet, вызывает в `classify` проверку `is_go_binary(exe)` (`attach.rs:154`).
3. `is_go_binary` (`attach.rs:165-189`) пропускает только системные префиксы (`/System/`, `/usr/`, `/bin/`, `/sbin/`, `/Library/Apple/`, `/Applications/`) и системные каталоги Windows. Всё остальное — Homebrew в `/opt/homebrew`, `~/.cargo/bin`, вспомогательные процессы IDE, языковые серверы, Electron-приложения вне `/Applications` — читается подряд кусками по 1 МБ, пока не найдётся `\xff Go buildinf:` или не будет прочитано 96 МБ (`GO_SCAN_LIMIT`, `attach.rs:162`, `172-189`). Здесь расходится: у не-Go бинарника маркера нет, поэтому он всегда читается до конца файла или до 96 МБ.
4. Кэша нет. Каждое обновление списка снова читает те же файлы; если один бинарник запущен несколькими процессами (типично для helper-процессов приложений), он читается по разу на каждый процесс. С холодным кэшем это реальный дисковый ввод-вывод, с тёплым — всё равно сотни мегабайт копирования и `memmem`; цифру не замеряли.

Где именно проблема: проверка сканирует весь файл вместо одной секции с build info и повторяет это для неизменившихся бинарников.

## Что меняем

- Разбираем заголовок исполняемого файла (ELF, Mach-O, PE — например, крейтом `object`) и ищем маркер только в секции `.go.buildinfo` / `__go_buildinfo` или в начале сегмента данных.
- Кэшируем вердикт по ключу `(путь, размер, mtime)` в общей карте на процесс IDE.
- По желанию гоняем проверки по процессам параллельно на rayon.

## Не меняется

Состав и порядок списка Attach to Process для тех же процессов. Классификация java, node, python, dotnet не трогается. Пропуск системных каталогов остаётся.

## Критерий проверки

- Замер времени `attachable_processes()` на рабочей машине с обычным набором фоновых процессов, до и после, с холодным и тёплым кэшем ФС. Сейчас не измеряли.
- Список до и после совпадает.
- Юнит-тест `is_go_binary` на маленьком Go-бинарнике и на не-Go бинарнике (если в тестах уже есть подходящие фикстуры — не проверяли).

## Открытые вопросы

- Тянуть ли крейт `object` или хватит ручного разбора заголовков трёх форматов? Есть ли он уже в дереве зависимостей, не проверяли.
- Бывают ли Go-бинарники без секции `.go.buildinfo` (старые версии Go, stripped, упакованные UPX)? Если да, нужен запасной путь — ограниченное сканирование. Не проверяли.
- На Windows `list_processes` перечисляет процессы через ToolHelp; попадают ли туда процессы других пользователей, не смотрели.

## Текст для GitHub issue

Title: Attach to Process reads up to 96 MB of every candidate binary on each refresh

**Summary**

To detect Go programs, the Attach to Process list scans each candidate executable for the Go build-info marker, reading up to 96 MB per file, with no caching. Non-Go binaries are always read to the end or to 96 MB. The I/O pattern is confirmed by code reading; the latency impact has not been measured.

**Mechanism**

1. The user opens or refreshes Attach to Process; `debug_attachable_processes` runs `attach::attachable_processes` on a blocking thread (`crates/ide-host/src/ops/debug.rs:991-992`). `attachable_descendants` (`crates/ide-dap/src/attach.rs:411-425`) does the same check.
2. For every process from `ps -x` that is not java/node/python/dotnet, `classify` calls `is_go_binary(exe)` (`crates/ide-dap/src/attach.rs:154`).
3. `is_go_binary` (`attach.rs:165-189`) skips only a few system prefixes (`/System/`, `/usr/`, `/bin/`, `/sbin/`, `/Library/Apple/`, `/Applications/`) and Windows system dirs. Anything else (Homebrew under `/opt/homebrew`, `~/.cargo/bin`, IDE helpers, language servers, Electron apps outside `/Applications`) is read sequentially in 1 MB chunks until `\xff Go buildinf:` is found or 96 MB (`GO_SCAN_LIMIT`, `attach.rs:162`) are read.
4. Nothing is cached: every refresh re-reads the same binaries, and a binary shared by several processes is read once per process.

**Expected vs actual**

- Expected: a cheap, bounded check per distinct binary.
- Actual: up to 96 MB read per candidate process on every refresh.

**Proposed fix**

- Parse the executable header (ELF/Mach-O/PE, e.g. via the `object` crate) and look only at the `.go.buildinfo` / `__go_buildinfo` section or the start of the data segment; keep a bounded scan as a fallback if needed.
- Cache the verdict per `(path, size, mtime)` in a process-wide map.
- Optionally run per-process checks on rayon.

**How to verify**

Time `attachable_processes()` on a dev machine with typical background processes, before/after, cold and warm file cache; the returned list must be identical. Not measured yet. Whether every Go binary (old Go versions, stripped, packed) has the build-info section has not been checked.

## Решение

- Решение: берём с поправкой
- Приоритет: P2, сложность M
- Что поправить в proposal перед apply: сначала дедупликация внутри запроса и ограниченный кэш с заменой записи при изменении файла; разбор секций вторым этапом с сохранением резервного сканирования; rayon пока исключить. Учесть, что пропускаются и относительные пути. Тест маркера на границе буферов уже есть (attach.rs:525-538).
- Порядок и зависимости: независим, параллельно с остальными. Файлы: ide-dap/src/attach.rs, при добавлении зависимости Cargo.toml и Cargo.lock (`object` в Cargo.lock уже есть).
- Не проверено: реальные ELF, Mach-O, PE и выигрыш; риск ложных отрицательных результатов и устаревшего кэша.
