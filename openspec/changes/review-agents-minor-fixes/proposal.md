# Мелкие находки ревью агентов, плагинов и MCP

Тип — пакет мелких исправлений: стабильность и производительность. Нашли при статическом ревью main; ничего не собирали, не запускали и не замеряли. Каждый пункт можно брать в работу и закрывать отдельным PR.

## Проблема

### 1. Сессия Claude Code обрывается, если CLI напишет в stdout строку не в UTF-8

1. Читатель stdout сессии использует `BufReader::lines()` и превращает ошибку `next_line()` в `None` через `l.ok().flatten()` (`crates/ide-agent/src/native/claude/mod.rs:929-935`). Так же устроено чтение в `discover` (`mod.rs:125`).
2. `lines()` возвращает `InvalidData` на строке, которая не является UTF-8.
3. Обёртка или лаунчер печатает строку в системной кодовой странице (GBK, cp1251 на Windows) или сообщение о падении с сырыми байтами.
4. Здесь расходится: читатель принимает ошибку за конец потока, вызывает `reader_proc.end()` и `on_exit`, ход завершается ошибкой, хотя сам CLI может быть жив (`mod.rs:949-951`). Для stderr мы эту ловушку уже обошли: `ide_jsonrpc::output::read_lines` переживает такие строки (`crates/ide-jsonrpc/src/output.rs:87-90`).

Где именно проблема: `lines()` на stdout в `Session::launch` и `discover`. Сам триггер (не-UTF-8 в stdout `claude.cmd` или лаунчера) не воспроизводили.

### 2. stdio-мост MCP пересканирует весь буфер SSE на каждом фрейме

1. Длинный вызов инструмента отвечает потоком событий; последнее событие несёт весь результат, до мегабайт JSON.
2. На каждый фрейм тела `post_one` дописывает его в `buffer` и вызывает `take_events` (`crates/ide-mcp/src/stdio.rs:429-440`).
3. `take_events` ищет `\n\n` через `buffer.windows(2).position(...)` с начала буфера (`stdio.rs:446-461`).
4. Здесь расходится: пока большое событие не дошло целиком, каждый новый фрейм заново сканирует всё полученное. Время квадратично от размера события. Навскидку для 8 МиБ результата фреймами по 16 КиБ это около 500 проходов в среднем по 4 МиБ на однопоточном рантайме моста, который за это время не пересылает другие сообщения. Не измеряли.

Где именно проблема: поиск конца события в `take_events` всегда начинается с нуля.

### 3. Обновления субагентов переписывают весь файл задачи до четырёх раз в секунду

1. Во время хода с субагентами каждое уведомление `subagent_update` (и `user_question`) вызывает `persist_soon_for_epoch` (`crates/ide-agent/src/lib.rs:8837-8853`).
2. Сохранение планируется не чаще чем раз в `SAVE_DELAY` = 250 мс (`lib.rs:178`, `6203-6219`).
3. `save_locked` берёт блокировку `state` и глубоко копирует всю задачу: `entries`, `turns`, `saved_subagents()`, `applied_files`, `ide_mcp_invocations` и остальное (`lib.rs:6237-6283`). Сериализация и запись идут уже без блокировки.
4. Здесь расходится: на длинных задачах с большими выводами инструментов копия делается под той же блокировкой, которую на каждом чанке берёт потоковая обработка, а файл переписывается целиком до четырёх раз в секунду, пока субагенты активны. Как часто агенты реально шлют `subagent_update`, не измеряли.

Где именно проблема: каждое `subagent_update` ведёт к полной копии и полной перезаписи файла задачи.

### 4. Устаревшая запись discovery MCP может отправить сохранённый токен чужому процессу

1. IDE падает; её запись `servers/<pid>-<port>.json` остаётся.
2. Другой локальный процесс (любой пользователь машины) занимает этот порт.
3. Следующий `Discovery::write` решает, жива ли запись, только по TCP-подключению (`listening()`, `crates/ide-mcp/src/discovery.rs:72-86`), и оставляет её. `candidates` вообще не проверяет живость и отдаёт все записи (`discovery.rs:123-134`).
4. stdio-мост (`--mcp-stdio`) шлёт на этот адрес POST с `Authorization: Bearer <token>` из записи (`crates/ide-mcp/src/stdio.rs:404-406`).
5. Здесь расходится: при включённом «фиксированном токене» он хранится в `mcp/token` и переиспользуется следующим запуском IDE (`discovery.rs:27-39`, `crates/ide-host/src/mcp/service.rs:121-129`). Утёкший токен остаётся действующим. Без этой настройки токен уже мёртв, и вред сводится к запросам не по адресу.

Где именно проблема: живость записи определяется по порту, а не по процессу-владельцу. Сценарий не воспроизводили.

## Что меняем

1. Читаем stdout сессии сырыми строками (`read_until(b'\n')`), пробуем JSON по байтам, а не-JSON строки декодируем через `ide_jsonrpc::output::decode` и отдаём в `keep_output` и `on_stderr`. То же в `discover`.
2. В `take_events` запоминаем, до какого места уже искали (минус один байт), и ищем только в новом хвосте; либо используем `memchr::memmem`.
3. Для сохранений по `subagent_update` увеличиваем задержку или сохраняем только часть субагентов; копию для `TaskFile` строим из разделяемых `Arc`, а не глубоким клонированием. Конкретный вариант выбираем после замера.
4. Запись считаем устаревшей, если её `pid` не жив (или это не процесс OpenIDEA), а не только когда порт не отвечает; такие записи `candidates` пропускает.

## Не меняется

- Протокол с Claude Code CLI и обработка stderr.
- Формат SSE и поведение моста на корректных потоках.
- Формат файла задачи и момент финального сохранения при завершении.
- Формат файлов discovery и логика выбора основной записи.

## Критерий проверки

1. Юнит-тест с фейковым `Cli`: stdout выдаёт `b"\xff\xfe junk\n"`, затем корректный `control_response`; сессия остаётся живой. Не гоняли.
2. Юнит-тест: событие 8 МиБ кусками по 16 КиБ, время `take_events` до и после; результат событий совпадает. Не измеряли.
3. Сессия с субагентами и транскриптом около 20 МБ: время `save_locked` и время удержания блокировки (tracing span) до и после. Не измеряли.
4. Юнит-тест: запись с мёртвым `pid`, порт которой слушает тестовый listener; `candidates` её не возвращает. Не гоняли.

## Открытые вопросы

- Пункт 1: насколько реален не-UTF-8 вывод в stdout у `claude.cmd` на Windows, не проверяли.
- Пункт 3: есть ли смысл трогать это до замера на реальной сессии с субагентами.
- Пункт 4: как надёжно проверить «процесс OpenIDEA» по `pid` на всех трёх ОС; хватит ли проверки, что `pid` жив. Проверку живости по `pid` на Windows не смотрели.

## Текст для GitHub issue

### Пункт 1

Title: Claude Code session ends when the CLI writes a non-UTF-8 line to stdout

Summary: the session's stdout reader uses `BufReader::lines()` and treats a decoding error as end of stream, so one non-UTF-8 line kills a healthy session. The code path is confirmed by reading; the trigger was not reproduced.

Mechanism:

1. The reader maps `next_line()` errors to `None` via `l.ok().flatten()` (`crates/ide-agent/src/native/claude/mod.rs:929-935`); `discover` reads the same way (`mod.rs:125`).
2. `lines()` returns `InvalidData` for a non-UTF-8 line.
3. A wrapper or launcher prints a line in the system code page (GBK, cp1251 on Windows) or raw bytes from a crash.
4. The reader calls `end()` and `on_exit`, the turn fails with "Claude Code exited", though the CLI may be fine (`mod.rs:949-951`). Stderr already uses `ide_jsonrpc::output::read_lines`, which survives such lines (`crates/ide-jsonrpc/src/output.rs:87-90`).

Expected vs actual: a stray non-JSON, non-UTF-8 line should be logged and skipped; instead the session ends.

Proposed fix: read raw lines with `read_until(b'\n')`, try JSON on the bytes, and pass non-JSON lines through `ide_jsonrpc::output::decode` to `keep_output`/`on_stderr`. Same in `discover`.

How to verify: unit test with a fake `Cli` whose stdout emits `b"\xff\xfe junk\n"` then a valid `control_response`; the session stays alive. Not run.

### Пункт 2

Title: stdio MCP bridge rescans the whole SSE buffer on every frame

Summary: `take_events` searches for the event terminator from the start of the buffer on every body frame, which is quadratic in the size of a large event. Found by static review; not measured.

Mechanism:

1. A long tool call answers on an event stream; the final event can carry megabytes of JSON.
2. For each frame, `post_one` appends to `buffer` and calls `take_events` (`crates/ide-mcp/src/stdio.rs:429-440`).
3. `take_events` searches `\n\n` with `buffer.windows(2).position(...)` from offset 0 (`stdio.rs:446-461`).
4. While a large event is incomplete, every frame rescans everything received so far. Rough estimate for an 8 MiB event in 16 KiB frames: ~500 scans averaging 4 MiB on the bridge's single-threaded runtime, delaying other messages. Not measured.

Expected vs actual: O(n) work per event; actually O(n²).

Proposed fix: remember the scanned offset (minus one byte) and search only the new tail, or use `memchr::memmem`.

How to verify: unit test feeding an 8 MiB event in 16 KiB chunks; time `take_events` before and after and check the events are identical. Not measured.

### Пункт 3

Title: Subagent updates rewrite the whole agent task file up to four times a second

Summary: every `subagent_update` schedules a full task save (at most every 250 ms), which deep-clones the whole transcript under the task state lock and rewrites the JSON file. Code path confirmed by reading; how often agents send `subagent_update` was not measured.

Mechanism:

1. `apply` calls `persist_soon_for_epoch` on every `subagent_update` / `user_question` (`crates/ide-agent/src/lib.rs:8837-8853`).
2. Saves are coalesced to one per `SAVE_DELAY` = 250 ms (`lib.rs:178`, `6203-6219`).
3. `save_locked` deep-clones `entries`, `turns`, `saved_subagents()`, `applied_files`, `ide_mcp_invocations`, … under the `state` lock, then serializes and rewrites `<id>.json` (`lib.rs:6237-6283`).
4. On long tasks, the clone competes for the lock used by every streamed chunk, and disk writes grow with the transcript while subagents are active.

Expected vs actual: subagent progress should cost little; actually each save is O(transcript).

Proposed fix: for subagent progress, use a longer delay or save only the subagent part (or an append-only journal); build `TaskFile` from `Arc`-shared entries instead of deep clones. Pick after measuring.

How to verify: a subagent session with a ~20 MB transcript; measure `save_locked` time and lock hold time (tracing span) before and after. Not measured.

### Пункт 4

Title: Stale MCP discovery entries can send the kept bearer token to an unrelated process

Summary: discovery decides whether an entry is alive only by connecting to its port, and `candidates` doesn't check at all. If another process takes the port of a crashed IDE, the stdio bridge sends it the entry's bearer token. With the fixed-token option that token stays valid for the next IDE run. Suspected; not reproduced.

Mechanism:

1. The IDE crashes; `servers/<pid>-<port>.json` stays.
2. Another local process binds that port.
3. `Discovery::write` keeps the entry because `listening()` succeeds (`crates/ide-mcp/src/discovery.rs:72-86`); `candidates` returns all entries without a liveness check (`discovery.rs:123-134`).
4. The `--mcp-stdio` bridge POSTs to it with `Authorization: Bearer <token>` (`crates/ide-mcp/src/stdio.rs:404-406`).
5. With the fixed-token option the token is kept in `mcp/token` and reused (`discovery.rs:27-39`, `crates/ide-host/src/mcp/service.rs:121-129`), so the leaked token remains valid.

Expected vs actual: entries of dead IDE processes are ignored; actually they're used as long as something listens on the port.

Proposed fix: treat an entry as stale when its `pid` is not alive (or is not an OpenIDEA process); skip such entries in `candidates` and remove them in `write`.

How to verify: unit test with an entry whose `pid` is dead and whose port is bound by a test listener; `candidates` must not return it. Not run.

## Решение

- Решение: берём с поправкой. При apply разбить на отдельные PR по пунктам, пункт 4 вывести из мелких исправлений в самостоятельный change.
- Приоритет: P0 (из-за пункта 4), сложность L суммарно
- Что поправить в proposal перед apply: пункты ниже. Утверждение "частично" относится к пункту 3.
- Порядок и зависимости: пункт 1 после `review-agents-claude-launch-leaks-process` (один блок чтения и жизненного цикла в `ide-agent/native/claude/mod.rs`). В `ide-mcp/stdio.rs` пункт 4 перед пунктом 2, параллельно можно при разделении `post_one` и `take_events`. Пункт 4 в первой волне.
- Не проверено: реальная эксплуатация пункта 4 и совместимость проверки с существующими клиентами.

Пункты:

- 1. Claude stdout: берём, P2 / S. `next_line()` обрывает чтение при ошибке UTF-8, в `discover` ошибка идёт через `?`, в сессии превращается в EOF. Читать JSON по байтам, диагностические строки декодировать отдельно. Лимит `read_lines` в 8 КиБ к JSON не применять.
- 2. SSE: берём, P2 / S. `take_events` ищет разделитель с начала, мост на однопоточном runtime. Хранить позицию поиска с перекрытием в один байт, корректировать после удаления события. Одного `memmem` недостаточно.
- 3. Сохранение задачи: берём с поправкой, P2 / M. Копирование под `state.lock()` подтверждено, но коалесцирование и `spawn_blocking` уже есть. Сначала измерить удержание блокировки и стоимость записи. Журнал или большее окно потери данных без обоснования не вводить.
- 4. MCP discovery: берём с поправкой, P0 / M–L, отдельным change. `candidates` возвращает устаревшую запись, `post_one` отдаёт сохранённый bearer без проверки сервера. `fixed_token` по умолчанию выключен (`ide-core/settings.rs:807`), но тело запроса мост может отправить чужому получателю. Проверки PID недостаточно (переиспользование PID, гонка между проверкой и подключением), нужна проверка подлинности сервера до передачи секрета. Если меняется протокол, нужен отдельный design и OpenSpec delta.
