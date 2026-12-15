# Мелкие правки в клиентах данных: hex BLOB, строки ClickHouse, чтение тела HTTP, листенеры веб-сервера

Тип — производительность и утечки ресурсов. Severity по ревью — low у всех четырёх пунктов.

Все пункты нашли при статическом ревью снимка `main`. По коду подтверждены, ничего не замеряли и в приложении не воспроизводили.

## Проблема

1. Hex для бинарных ячеек БД. На странице в 500 строк с `BLOB`/`bytea` по 5 МБ `cell` для каждой бинарной ячейки вызывает `hex` (`crates/ide-db/src/conn.rs:642-643`, а для невалидного UTF-8 ещё `bytes_text`, `conn.rs:622-627`). `hex` на каждый байт делает `format!("{b:02X}")`, то есть отдельную строку (`conn.rs:586-593`). Только когда вся страница построена, `execute_statements` вызывает `cap_cells` и режет ячейки до лимита (`crates/ide-host/src/ops/db.rs:671-672`). Здесь расходится: ради нескольких сотен символов на ячейку страница стоит около 2,5 млрд аллокаций и около 5 ГБ строк.
2. Длинные строки ClickHouse. В ответе есть строка с ячейкой на 20 МБ, reqwest отдаёт её кусками по несколько КБ. `RowReader::push` на каждый кусок дописывает его в `pending`, ищет `\n` с начала всего буфера и, если не нашёл, копирует весь буфер обратно в `pending` (`crates/ide-db/src/clickhouse.rs:647-657`). Здесь расходится: для строки длиной L и кусков размера c это около L²/(2c) байт просмотра и копирования, для 20 МБ и 16 КБ — порядка 12 ГБ работы на одну строку. Читатель в `workspace_input.rs:786-802` уже делает это линейно, просматривая только новый кусок.
3. Тело HTTP-ответа после лимита 16 МиБ. Пользователь шлёт `GET` на файл в 4 ГБ или на бесконечный поток (SSE, хвост лога). `execute` сохраняет первые 16 МиБ, а дальше продолжает звать `response.chunk()` только ради подсчёта `size` (`crates/ide-http/src/exec.rs:501-515`). Таймаута чтения у клиента нет, только `connect_timeout` (`crates/ide-http/src/client.rs:58-63`). Здесь расходится: панель ответа пуста, пока не скачаны все 4 ГБ, бесконечный поток не завершается без Cancel, а сервер, замолчавший после заголовков, вешает запрос навсегда.
4. Листенеры встроенного веб-сервера. Пользователь открывает в браузере несколько HTML-файлов, лежащих прямо в домашней папке, или dot-файлы вне проекта. Для каждого `outside` возвращает `Serves::File(<этот файл>)` (`crates/ide-web/src/server.rs:203-210`). `root` переиспользует корень, только если совпадают и `dir`, и `serves`, иначе занимает новый loopback-порт и запускает новую задачу `accept_root` (`server.rs:214-250`). `accept_root` крутится вечно, сигнала остановки у неё нет, `roots` никто не чистит (`server.rs:298-318`), `stop_file_api` останавливает только основной листенер (`server.rs:150`). Здесь расходится: каждое такое превью держит открытый сокет и задачу до конца сессии.

Где именно проблема, по пунктам: hex строится целиком до обрезки; `RowReader` пересматривает и копирует весь хвост; чтение ответа не останавливается на лимите; корни веб-сервера не освобождаются.

## Что меняем

1. Пишем hex-цифры по таблице в заранее выделенный буфер (или берём крейт `hex`) и передаём лимит ячейки в `drain`/`cell`, чтобы бинарные значения кодировались только до лимита, с пометкой об обрезке, как делает `cap_cells`.
2. В `RowReader::push` ищем `\n` только в новом куске (как `ClickhouseLines::push`) и убираем прочитанное через `Vec::drain(..start)`, а не копированием остатка.
3. Перестаём читать после `MAX_BODY`: `size` берём из `Content-Length`, если он есть, иначе показываем «больше 16 МиБ», ответ бросаем. Таймаут чтения настраиваемый (у IntelliJ есть директивы `@timeout` / `@connection-timeout`), значение по умолчанию — решение по продукту.
4. Либо один корень на папку со списком разрешённых файлов, либо чистка простаивающих корней и сигнал остановки для `accept_root`, как у `accept_primary`.

## Не меняется

- Пункт 1: что видит пользователь в ячейке (hex с префиксом `0x`, обрезка по лимиту).
- Пункт 2: разбор строк и ошибки ClickHouse.
- Пункт 3: первые 16 МиБ тела и флаг `truncated`.
- Пункт 4: изоляция корней по origin и правило «вне проекта в домашней папке отдаём только сам файл».

## Критерий проверки

1. Criterion-бенч `hex` на 1 МБ и тест SQLite с большими BLOB, проверяющий пиковую память одной страницы. Не замеряли.
2. Юнит-тест: строка в 10 МБ кусками по 4 КБ в `RowReader` укладывается в ограничение по времени, или criterion-бенч. Не замеряли.
3. Тест с loopback-сервером, который шлёт бесконечное chunked-тело: `execute` возвращается после 16 МиБ.
4. Тест: превью N разных файлов из домашней папки держит ограниченное число `roots` и листенеров.

## Открытые вопросы

- Пункт 3: при раннем обрыве без `Content-Length` мы теряем точный `size`. Устраивает ли «больше 16 МиБ»? Какой таймаут чтения по умолчанию и нужен ли он вообще — решать вам.
- Пункт 4: вариант «один корень на папку» сливает разные файлы из домашней папки в один origin. В коде есть тест аудита безопасности «each root is its own origin» (`server.rs:798-799`), он про разные папки, но объединение файлов в одной папке надо отдельно согласовать с этим требованием. Вариант с чисткой простаивающих корней этого не меняет, его и предлагаем по умолчанию.

## Текст для GitHub issue

### 1

Title: Database: binary cells are hex-encoded with one String allocation per byte, in full, before the cell limit is applied

**Summary**: `hex` formats every byte with `format!("{b:02X}")`, and binary cells are encoded in full before `cap_cells` truncates them. Confirmed by static review; not measured.

**Mechanism**

1. A table has `BLOB`/`bytea` values of 5 MB; the user opens a 500-row page.
2. `cell` calls `hex` for binary values (`crates/ide-db/src/conn.rs:642-643`; also via `bytes_text`, `conn.rs:622-627`). `hex` allocates a temporary `String` per byte (`conn.rs:586-593`).
3. Only after the whole page is built, `execute_statements` calls `cap_cells` (`crates/ide-host/src/ops/db.rs:671-672`).
4. Result: ~2.5 billion allocations and ~5 GB of strings to show a few hundred characters per cell.

**Expected vs actual**: encoding cost bounded by the cell limit vs. full encoding with per-byte allocations.

**Proposed fix**: write hex digits from a lookup table into a pre-sized buffer (or use the `hex` crate); pass the cell limit into `drain`/`cell` and encode binary values only up to it, marking the cell truncated as `cap_cells` does.

**How to verify**: criterion bench of `hex` on 1 MB; SQLite test with large BLOBs checking peak memory of one page. Not measured.

### 2

Title: ClickHouse: rows longer than one network chunk are rescanned and copied on every chunk (quadratic)

**Summary**: `RowReader::push` searches the whole pending buffer for `\n` and copies the remainder back on every chunk. Confirmed by static review; not measured.

**Mechanism**

1. A result row contains a 20 MB cell; reqwest delivers it in chunks of a few KB.
2. For each chunk, `push` appends to `pending`, scans from the start of the buffer, and if no newline is found copies the whole buffer back with `buffer[start..].to_vec()` (`crates/ide-db/src/clickhouse.rs:647-657`).
3. Cost is ~L²/(2c) bytes; for L = 20 MB, c = 16 KB that is ~12 GB of work for one row. `ClickhouseLines::push` (`crates/ide-db/src/workspace_input.rs:786-802`) already does this linearly.

**Expected vs actual**: linear vs. quadratic in row length.

**Proposed fix**: scan only the new chunk for `\n` and drop consumed bytes with `Vec::drain(..start)` instead of copying the remainder.

**How to verify**: unit test feeding a 10 MB line in 4 KB chunks to `RowReader` with a time bound, or a criterion bench. Not measured.

### 3

Title: HTTP Client: after the 16 MiB display limit the response is still read to the end, with no read timeout

**Summary**: `execute` keeps reading the response after `MAX_BODY` only to count its size, and the client has no read timeout. Confirmed by static review; not reproduced.

**Mechanism**

1. The user sends `GET` to a 4 GB file or to an endless stream (SSE, log tail).
2. `execute` keeps the first 16 MiB and keeps calling `response.chunk()` to count `size` (`crates/ide-http/src/exec.rs:501-515`).
3. The client sets only `connect_timeout` (`crates/ide-http/src/client.rs:58-63`).
4. The response panel shows nothing until the whole body is downloaded; an endless stream never completes without Cancel; a server stalling after the headers hangs the request indefinitely.

**Expected vs actual**: the response is shown once 16 MiB are read vs. waiting for the end of the body.

**Proposed fix**: stop reading at `MAX_BODY` (take `size` from `Content-Length` when present, otherwise report "more than 16 MiB") and drop the response. Consider a configurable read timeout (IntelliJ's HTTP Client has `@timeout` / `@connection-timeout`); the default is a product decision.

**How to verify**: test with a loopback server sending an endless chunked body: `execute` must return after 16 MiB.

### 4

Title: Built-in web server: each previewed file outside a project opens a listener that is never closed

**Summary**: previewing files in or above the home folder (or dot files) creates a new root per file, each with its own loopback listener and accept task, and nothing ever removes them. Confirmed by static review; not reproduced.

**Mechanism**

1. The user opens several HTML files located directly in the home folder, or dot files, outside any project.
2. `outside` returns `Serves::File(<that file>)` for each (`crates/ide-web/src/server.rs:203-210`).
3. `root` reuses a root only when both `dir` and `serves` match; otherwise it binds a new port and spawns `accept_root` (`server.rs:214-250`).
4. `accept_root` loops forever with no shutdown signal, `roots` is never pruned, and `stop_file_api` only stops the primary listener (`server.rs:150, 298-318`).

**Expected vs actual**: a bounded number of listeners vs. one listener and task per previewed file for the rest of the session.

**Proposed fix**: prune idle roots and give `accept_root` a shutdown signal like `accept_primary`; alternatively reuse one root per directory with an allowed-files set (check against the "each root is its own origin" security test first, `server.rs:798-799`).

**How to verify**: test that previewing N different home-folder files keeps `roots.len()` and the number of listeners bounded.

## Решение

- Решение: берём с поправкой, но пакет разбиваем на четыре change (все четыре механизма подтверждены; объединённый PR нарушает правило «одна проблема на PR»). При apply разбить на отдельные PR по пунктам. Пункты нельзя считать низкоприоритетными, особенно большие BLOB и бесконечные HTTP-ответы.
- Приоритет: P1 для пакета, сложность L (оценка на весь пакет)
- Что поправить в proposal перед apply: по пунктам.
  1. Hex BLOB: берём с поправкой, P1, M. Табличное кодирование и раннее ограничение. Сохранить полные UTF-16 `length` и `fnv1a_utf16` из `cap_cells:85–106`, вычисляя их без создания полной hex-строки. Риск средний.
  2. ClickHouse `RowReader`: берём, P2, S. `clickhouse.rs:647–657` повторно сканирует и копирует хвост; применить алгоритм `workspace_input.rs:786–802`. Риск низкий.
  3. HTTP после 16 МиБ: ждёт мейнтейнера, P1, M. `exec.rs:501–515` читает до EOF, явного таймаута чтения в `client.rs` нет. Риск средний: меняются `size`, `total_ms` и момент завершения.
  4. Листенеры веб-сервера: ждёт мейнтейнера, P2, M. `root` создаёт отдельный listener, `accept_root` работает бессрочно. Риск средний: срок действия URL и изоляция origin.
- Порядок и зависимости:
  - Hex BLOB после `review-data-db-cancel-needs-pool-slot` и `review-data-db-first-page-undrained-stream` (общий `conn.rs`, также `drain`, `execute_from`, курсоры, передача параметров); перенос `db_statements` из `review-data-db-split-main-thread` раньше (общий `ops/db.rs`).
  - HTTP после 16 МиБ после `review-data-http-redirect-origin-check` и согласованно с `review-data-http-file-body-size` (общий `exec.rs`).
  - ClickHouse и веб-сервер независимы друг от друга и от остальных, параллельно после разделения пакета.
- Не проверено: точные объёмы аллокаций, фактическая нагрузка ClickHouse, продолжительность SSE, рост числа сокетов.

### Принятое решение

- HTTP-ответ: раннее завершение после первого байта сверх лимита, сохранение `truncated` и явное отображение нижней границы размера, если надёжной полной длины нет. Общий таймаут чтения рассматривать отдельно. Почему: дочитывание до конца даёт точный размер, но допускает бесконечное ожидание. Мейнтейнеру подтвердить показ размера как нижней границы.
- Веб-сервер: отдельные origin сохраняем, добавляем управляемое завершение и очистку неактивных корней с защитой активных превью. Почему: общий listener объединил бы origin разных файлов. Мейнтейнеру подтвердить срок бездействия и то, что старые URL могут перестать работать.
