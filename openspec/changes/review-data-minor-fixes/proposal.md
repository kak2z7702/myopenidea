# Мелкие правки в клиентах данных: строки ClickHouse, чтение тела HTTP

Тип — производительность. Severity по ревью — low у всех пунктов. Номера пунктов прежние.

Все пункты нашли при статическом ревью снимка `main`. По коду подтверждены, ничего не замеряли и в приложении не воспроизводили.

## Проблема

2. Длинные строки ClickHouse. В ответе есть строка с ячейкой на 20 МБ, reqwest отдаёт её кусками по несколько КБ. `RowReader::push` на каждый кусок дописывает его в `pending`, ищет `\n` с начала всего буфера и, если не нашёл, копирует весь буфер обратно в `pending` (`crates/ide-db/src/clickhouse.rs:654-664`). Здесь расходится: для строки длиной L и кусков размера c это около L²/(2c) байт просмотра и копирования, для 20 МБ и 16 КБ — порядка 12 ГБ работы на одну строку. Читатель в `workspace_input.rs:786-802` уже делает это линейно, просматривая только новый кусок.
3. Тело HTTP-ответа после лимита 16 МиБ. Пользователь шлёт `GET` на файл в 4 ГБ или на бесконечный поток (SSE, хвост лога). `execute` сохраняет первые 16 МиБ, а дальше продолжает звать `response.chunk()` только ради подсчёта `size` (`crates/ide-http/src/exec.rs:575-589`). Таймаута чтения у клиента нет, только `connect_timeout` (`crates/ide-http/src/client.rs:119`). Здесь расходится: панель ответа пуста, пока не скачаны все 4 ГБ, бесконечный поток не завершается без Cancel, а сервер, замолчавший после заголовков, вешает запрос навсегда.

Где именно проблема, по пунктам: `RowReader` пересматривает и копирует весь хвост; чтение ответа не останавливается на лимите.

## Что меняем

2. В `RowReader::push` ищем `\n` только в новом куске (как `ClickhouseLines::push`) и убираем прочитанное через `Vec::drain(..start)`, а не копированием остатка.
3. Перестаём читать после `MAX_BODY`: `size` берём из `Content-Length`, если он есть, иначе показываем «больше 16 МиБ», ответ бросаем. Таймаут чтения настраиваемый (у IntelliJ есть директивы `@timeout` / `@connection-timeout`), значение по умолчанию — решение по продукту.

## Замер пункта 2 (2026-12-29)

Сборка `release-fast` от `upstream/main` 2b2847d3, ClickHouse 25.8 в Docker на той же машине (Linux x86-64, 4 ядра), одна строка с одной ячейкой, время всего `DbManager::execute`, включая загрузку. Сеть ограничивали `tc`. «С правкой»: алгоритм `ClickhouseLines::push`.

| Ячейка | Без ограничения сети, main | с правкой     | 1 Гбит/с, main | с правкой     | 100 Мбит/с, main | с правкой     |
| ------ | -------------------------- | ------------- | -------------- | ------------- | ---------------- | ------------- |
| 5 МБ   | 0,06–0,09 с                | 0,03–0,06 с   | 0,08–0,10 с    | 0,08 с        | 0,46 с           | 0,45–0,46 с   |
| 10 МБ  | 0,16–0,23 с                | 0,07–0,10 с   | 0,17–0,20 с    | 0,14–0,17 с   | 0,94–0,97 с      | 0,92 с        |
| 20 МБ  | 0,62–0,80 с                | 0,13–0,19 с   | 0,58–0,78 с    | 0,32–0,34 с   | 1,91–1,92 с      | 1,86–1,87 с   |
| 50 МБ  | 5,3–6,6 с                  | 0,33–0,53 с   | 5,2–5,8 с      | 0,82–0,97 с   | 6,5–7,1 с        | 4,7–4,8 с     |

- Страница из 100 строк по 1 МБ читается одинаково в пределах разброса.
- Оценка «12 ГБ работы на 20 МБ» считала куски по 16 КБ. Настоящие куски обычно 30–370 КБ: пока идёт просмотр, данные копятся в сокете, и следующий кусок больше. Поэтому потеря меньше.
- На 100 Мбит/с main занимает ядро процессора почти на всё время загрузки: 1,5 с на 20 МБ против 0,15 с.

## Не меняется

- Пункт 2: разбор строк и ошибки ClickHouse.
- Пункт 3: первые 16 МиБ тела и флаг `truncated`.

## Критерий проверки

2. Юнит-тест: строка в 10 МБ кусками по 4 КБ в `RowReader` укладывается в ограничение по времени, или criterion-бенч. Не замеряли.
3. Тест с loopback-сервером, который шлёт бесконечное chunked-тело: `execute` возвращается после 16 МиБ.

## Открытые вопросы

- Пункт 3: при раннем обрыве без `Content-Length` мы теряем точный `size`. Устраивает ли «больше 16 МиБ»? Какой таймаут чтения по умолчанию и нужен ли он вообще — решать вам.

## Снято при сверке 2026-12-22

- Пункт 1 (hex для BLOB): вынесен в отдельный change `review-data-hex-blob-encoding`.
- Пункт 4 (листенеры веб-сервера): не стоит делать. Код прежний (`crates/ide-web/src/server.rs:203-250`), но цена превью — один сокет и одна спящая задача, и только для файлов прямо в домашней папке или dot-файлов вне проекта. Повторное превью того же файла берёт готовый корень. Чистка простаивающих корней сломала бы уже открытые во вкладках URL.

## Текст для GitHub issue

### 2

Title: ClickHouse: rows longer than one network chunk are rescanned and copied on every chunk (quadratic)

**Summary**: `RowReader::push` searches the whole pending buffer for `\n` and copies the remainder back on every chunk. Confirmed by static review; not measured.

**Mechanism**

1. A result row contains a 20 MB cell; reqwest delivers it in chunks of a few KB.
2. For each chunk, `push` appends to `pending`, scans from the start of the buffer, and if no newline is found copies the whole buffer back with `buffer[start..].to_vec()` (`crates/ide-db/src/clickhouse.rs:654-664`).
3. Cost is ~L²/(2c) bytes; for L = 20 MB, c = 16 KB that is ~12 GB of work for one row. `ClickhouseLines::push` (`crates/ide-db/src/workspace_input.rs:786-802`) already does this linearly.

**Expected vs actual**: linear vs. quadratic in row length.

**Proposed fix**: scan only the new chunk for `\n` and drop consumed bytes with `Vec::drain(..start)` instead of copying the remainder.

**How to verify**: unit test feeding a 10 MB line in 4 KB chunks to `RowReader` with a time bound, or a criterion bench. Not measured.

### 3

Title: HTTP Client: after the 16 MiB display limit the response is still read to the end, with no read timeout

**Summary**: `execute` keeps reading the response after `MAX_BODY` only to count its size, and the client has no read timeout. Confirmed by static review; not reproduced.

**Mechanism**

1. The user sends `GET` to a 4 GB file or to an endless stream (SSE, log tail).
2. `execute` keeps the first 16 MiB and keeps calling `response.chunk()` to count `size` (`crates/ide-http/src/exec.rs:575-589`).
3. The client sets only `connect_timeout` (`crates/ide-http/src/client.rs:119`).
4. The response panel shows nothing until the whole body is downloaded; an endless stream never completes without Cancel; a server stalling after the headers hangs the request indefinitely.

**Expected vs actual**: the response is shown once 16 MiB are read vs. waiting for the end of the body.

**Proposed fix**: stop reading at `MAX_BODY` (take `size` from `Content-Length` when present, otherwise report "more than 16 MiB") and drop the response. Consider a configurable read timeout (IntelliJ's HTTP Client has `@timeout` / `@connection-timeout`); the default is a product decision.

**How to verify**: test with a loopback server sending an endless chunked body: `execute` must return after 16 MiB.

## Решение

- Решение: берём с поправкой, но пакет разбиваем (механизмы подтверждены; объединённый PR нарушает правило «одна проблема на PR»). При apply разбить на отдельные PR по пунктам. Пункты нельзя считать низкоприоритетными, особенно бесконечные HTTP-ответы.
- Приоритет: P1 для пакета, сложность L (оценка на весь пакет)
- Что поправить в proposal перед apply: по пунктам. 2. ClickHouse `RowReader`: берём, P2, S. `clickhouse.rs:647–657` повторно сканирует и копирует хвост; применить алгоритм `workspace_input.rs:786–802`. Риск низкий. 3. HTTP после 16 МиБ: ждёт мейнтейнера, P1, M. `exec.rs:501–515` читает до EOF, явного таймаута чтения в `client.rs` нет. Риск средний: меняются `size`, `total_ms` и момент завершения.
- Порядок и зависимости:
  - HTTP после 16 МиБ: после PR #10743 (общий `exec.rs`) и согласованно с `review-data-http-file-body-size`.
  - ClickHouse ни от чего не зависит.
- Не проверено: фактическая нагрузка ClickHouse, продолжительность SSE.

### Принятое решение

- HTTP-ответ: раннее завершение после первого байта сверх лимита, сохранение `truncated` и явное отображение нижней границы размера, если надёжной полной длины нет. Общий таймаут чтения рассматривать отдельно. Почему: дочитывание до конца даёт точный размер, но допускает бесконечное ожидание. Мейнтейнеру подтвердить показ размера как нижней границы.
