# Не возвращать в пул соединение с недочитанным результатом первой страницы

Тип — исправление (производительность и стабильность). Severity по ревью — high.

## Проблема

Нашли при статическом ревью снимка `main`. В приложении не воспроизводили, ничего не замеряли. Поведение sqlx и bb8 сверили по исходникам из кеша Cargo (sqlx на ревизии `9894985`, bb8 0.9.1), они совпадают с версиями из `Cargo.toml`. Для PostgreSQL и MySQL путь подтверждён по коду, для SQL Server только подозреваем: исходников tiberius локально не было.

1. Пользователь в консоли PostgreSQL или MySQL запускает `SELECT * FROM big_table` на таблице в 100 млн строк, размер страницы по умолчанию 500.
2. `Pool::execute_from` берёт соединение из пула через `Held::acquire` и запускает запрос (`crates/ide-db/src/conn.rs:1432-1442`). Первая страница (`skip == 0`) не идёт через курсор, условие `skip > 0 || protected` пропускает её мимо (`crates/ide-db/src/lib.rs:2351`).
3. Макрос `fetch!` открывает `raw_sql(...).fetch_many(conn)` (`conn.rs:743-750`). При простом протоколе сервер шлёт все строки результата подряд.
4. `drain` набирает 500 строк, видит 501-ю, ставит `has_more = true` и выходит из цикла (`conn.rs:728-732`). `fetch!` бросает поток. Сервер продолжает слать оставшиеся строки в сокет, sqlx помнит, что ждёт `ReadyForQuery`.
5. `release_after` видит обычный `SELECT` и возвращает соединение в пул: выбрасывает его только если SQL открыл транзакцию (`conn.rs:1873-1877`). `has_broken` для PostgreSQL проверяет только закрытое соединение и read-only транзакцию, для MySQL всегда `false` (`conn.rs:195-197, 322-325`).
6. Пользователь запускает следующий запрос. bb8 при выдаче соединения по умолчанию проверяет его (`test_on_check_out = true`) и вызывает `is_valid`, то есть `ping` (`conn.rs:191-193`). В sqlx `ping` у обоих драйверов сначала вызывает `wait_until_ready()`, а тот читает и выбрасывает все оставшиеся строки прошлого результата.
7. Здесь расходится: новый запрос ждёт, пока по сети придёт весь прошлый результат. Ожидание идёт внутри `Held::acquire` (`conn.rs:1432`) или внутри `backend_id!` (`conn.rs:2148`), а оба места стоят до `tokio::select!` на `cancel`. Кнопка Cancel ничего не делает. Ожидание кончается, когда дочитали всё, или когда срабатывает `connection_timeout` bb8 (по умолчанию 30 с). Во втором случае пользователь видит «timed out connecting to the database» на запросе, который ни при чём.
8. В сессии ручного коммита соединение держится нарочно (`crates/ide-db/src/manual_session.rs:84-91`). После большого `SELECT` следующий `UPDATE` или `COMMIT` в той же транзакции всегда ждёт полной вычитки.

Для сравнения: путь через курсор уже закрывает соединение, если поток не дочитан, «rather than left to be drained» (`crates/ide-db/src/conn/cursor.rs:229-230, 296-298`).

Где именно проблема: соединение с недочитанным потоком результата возвращается в пул (или остаётся в сессии) как свободное.

## Что меняем

- В режиме автокоммита, когда `drain` вернул `has_more == true` на соединении sqlx PostgreSQL или MySQL, выбрасываем соединение, как это уже делает `cursor::serve`. Вариант лучше: начинать курсор уже с первой страницы для пулов с `keeps_cursors()` (убрать условие `skip > 0 || protected` в `lib.rs:2351`). Тогда вторая страница продолжит тот же поток, а не перезапустит запрос.
- В сессии ручного коммита выбросить соединение нельзя, там транзакция. При `has_more` отправляем `pg_cancel_backend` / `KILL QUERY` для этого backend или читаем результат через `DECLARE … CURSOR` и `FETCH n` (PostgreSQL), чтобы сервер не слал больше страницы. Какой вариант выбрать — решаем при design.
- SQL Server: проверяем, вычитывает ли tiberius хвост на следующем `simple_query`. Если да, делаем так же.

## Не меняется

- Формат результата, размер страницы, флаг `has_more` и то, что видит пользователь на первой странице.
- Поведение курсоров для следующих страниц и защищённых (read-only) результатов.
- Сессия ручного коммита по-прежнему держит одно соединение на транзакцию.

## Критерий проверки

Интеграционный тест в `crates/ide-db/tests/integration/postgres.rs`: создаём таблицу примерно на 2 млн строк, запускаем `SELECT *` с `max_rows = 10`, затем на том же пуле `SELECT 1` и замеряем время. Отдельно проверяем, что отмена второго запроса возвращается быстрее секунды. До фикса не замеряли, цифр нет.

## Открытые вопросы

- Курсор с первой страницы или просто выбросить соединение? Курсор полезнее (страница 2 без перезапуска), но держит слот пула, а слотов всего 4.
- Как поступить в ручной транзакции: отмена на сервере или `DECLARE CURSOR`? Отмена проще, но для MySQL `KILL QUERY` посреди передачи результата мы не проверяли.
- Для SQL Server не проверяли, ведёт ли себя tiberius так же.

## Текст для GitHub issue

Title: Database: first result page leaves unread rows on the connection, next statement downloads the whole result and Cancel cannot stop it

**Summary**

For PostgreSQL and MySQL, the first page of a large result is read without a cursor. After `max_rows` rows the stream is dropped, but the connection goes back to the pool with the rest of the result still on the wire. The next checkout pings it, and sqlx's `ping` drains the entire previous result first. This happens outside the `select!` on `cancel`, so Cancel does nothing, and the wait can end in an unrelated "timed out connecting to the database" error. Found by static review; not reproduced, not measured. SQL Server is only suspected (tiberius sources not checked).

**Mechanism**

1. User runs `SELECT * FROM big_table` (e.g. 100M rows) in a PostgreSQL/MySQL console, page size 500.
2. `Pool::execute_from` acquires a pooled connection (`crates/ide-db/src/conn.rs:1432-1442`). The first page (`skip == 0`) bypasses the cursor path (`crates/ide-db/src/lib.rs:2351`).
3. `fetch!` opens `raw_sql(...).fetch_many(conn)` (`conn.rs:743-750`); the server streams every row.
4. `drain` stops at row 501, sets `has_more = true` and breaks (`conn.rs:728-732`). The stream is dropped while the server is still sending rows; sqlx records a pending `ReadyForQuery`.
5. `release_after` only discards when the SQL opened a transaction (`conn.rs:1873-1877`); `has_broken` does not detect a pending result (`conn.rs:195-197, 322-325`). The connection returns to the bb8 pool.
6. Next statement: bb8 checks the connection out with `test_on_check_out = true` (bb8 default) and calls `is_valid` = `ping` (`conn.rs:191-193`). In sqlx, both PostgreSQL and MySQL `ping` call `wait_until_ready()`, which reads and discards the rest of the previous result.
7. This wait happens in `Held::acquire` or in `backend_id!` (`conn.rs:2148`), both before the `tokio::select!` on `cancel`. Cancel has no effect; the wait ends when the drain completes or when bb8's `connection_timeout` (30 s default) fires.
8. In a manual-commit session (`crates/ide-db/src/manual_session.rs:84-91`) the same connection is kept, so the next `UPDATE`/`COMMIT` always waits for the full drain.

The cursor path already closes a connection whose stream was not read to the end (`crates/ide-db/src/conn/cursor.rs:229-230, 296-298`).

**Expected vs actual**

- Expected: the next statement starts immediately; Cancel works.
- Actual: the next statement waits for the whole previous result to cross the network; Cancel is ignored; may fail with a connect timeout.

**Proposed fix**

- Auto-commit: when `drain` returns `has_more` on a sqlx PostgreSQL/MySQL connection, discard the connection (as `cursor::serve` does), or start a cursor from the first page for `keeps_cursors()` pools so page 2 continues the same stream.
- Manual-commit session: on `has_more`, cancel the query on the server (`pg_cancel_backend` / `KILL QUERY`), or read through `DECLARE … CURSOR` + `FETCH n` on PostgreSQL.
- SQL Server: check whether tiberius drains on the next query; if so, apply the same discard.

**How to verify**

Integration test in `crates/ide-db/tests/integration/postgres.rs`: ~2M-row table, `SELECT *` with `max_rows = 10`, then time `SELECT 1` on the same pool and check that cancelling it returns within a second. Not measured yet; no before numbers.

## Решение

- Решение: берём с поправкой
- Приоритет: P1, сложность L
- Что поправить в proposal перед apply:
  - SQL Server тоже подтверждён: Tiberius 0.13.0 вызывает `flush_stream()` перед `simple_query` (для PostgreSQL и MySQL это bb8 0.9.1 и SQLx `9894985`). Добавить его в proposal.
  - Первый этап: не возвращать недочитанное соединение в обычный пул, включая путь с выбранной схемой. Закреплённые сессии решить отдельно (там риск выше).
  - Автоматический `KILL QUERY` или `pg_cancel_backend` внутри пользовательской транзакции без доказательства сохранности её состояния не делать.
  - Курсор с первой страницы может занять все четыре слота и изменить семантику пагинации. Такой вариант требует `needs-decision`; в этот change не включать.
  - Риск высокий.
- Порядок и зависимости: после `review-data-db-cancel-needs-pool-slot`, до BLOB из `review-data-minor-fixes` (общие `conn.rs`, `drain`, `execute_from`, курсоры, передача параметров). Файлы: `ide-db/src/{conn.rs,lib.rs,manual_session.rs,console_session.rs}`, `conn/cursor.rs`.
- Не проверено: время вычитки на реальных серверах.
