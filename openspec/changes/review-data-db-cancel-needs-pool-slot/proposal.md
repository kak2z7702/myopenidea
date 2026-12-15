# Отменять запрос PostgreSQL и MySQL через отдельное соединение, а не через слот пула

Тип — исправление (стабильность). Severity по ревью — medium.

## Проблема

Нашли при статическом ревью снимка `main`. Путь по коду подтверждён, сценарий с занятым пулом не воспроизводили.

1. Пул PostgreSQL или MySQL держит 4 соединения (`crates/ide-db/src/conn.rs:1017` — `MAX = 4`, пулы строятся в `conn.rs:1157` и `conn.rs:1222` с `connection_timeout(timeout)`, по умолчанию 30 с, `conn.rs:1028`). Эти слоты делят: отменяемый запрос, до двух сессий ручной транзакции (`crates/ide-db/src/manual_session.rs:162`), консольные auto-сессии, открытый курсор результата (`crates/ide-db/src/conn/cursor.rs`) и запросы каталога и автодополнения.
2. Пользователь жмёт Cancel на долгом `UPDATE`. Макрос `run!` видит `cancel` и вызывает `pool.cancel_query("SELECT pg_cancel_backend(pid)")` (`conn.rs:2155-2159`). Курсор делает то же (`cursor.rs:247-250`).
3. Для обычного источника, не `transaction_read_only`, `cancel_query` вызывает `self.rows(&sql, 1)` (`conn.rs:1317`). Тот берёт соединение через `Held::acquire`, то есть через `get_owned()` bb8.
4. Здесь расходится: если остальные три слота заняты, отмена ждёт свободный слот до `connection_timeout`, 30 с. Если единственный свободный слот держит недочитанный результат (см. `review-data-db-first-page-undrained-stream`), `ping` сначала вычитывает его.
5. Пока идёт ожидание, запрос пользователя не возвращается, UI крутит индикатор, а сервер продолжает выполнять statement и держит блокировки.
6. Если bb8 отвалился по таймауту, ошибка проглатывается (`let _ =`), statement на сервере не отменён, а вызывающий код закрывает клиентское соединение. PostgreSQL замечает закрытого клиента только когда пишет в сокет, поэтому `UPDATE` без вывода продолжает работать.

Ветка для read-only пула прямо над этим местом (`conn.rs:1299-1315`) уже решает задачу: открывает отдельное соединение с таймаутом 2 с, с комментарием «all regular pool slots may be busy».

Где именно проблема: отмена запроса стоит в общей очереди за слотом пула, которого может не быть.

## Что меняем

Для всех отмен PostgreSQL и MySQL используем тот же путь, что для read-only пула: `p.inner.dedicated_connection()` с коротким таймаутом. Для PostgreSQL можно рассмотреть протокольный CancelRequest по ключу отмены `PgConnection`, тогда не нужен повторный логин.

## Не меняется

- SQL, которым отменяем (`pg_cancel_backend`, `KILL QUERY`), и поведение после отмены: соединение отменённого запроса выбрасывается.
- Read-only путь, он уже работает через отдельное соединение.
- Размер пула и таймаут подключения.

## Критерий проверки

Тест на пуле, где 4 слота заняты (3 ручные сессии или курсора плюс сам запрос): запускаем `SELECT pg_sleep(60)`, отменяем, проверяем, что вызов вернулся примерно за 2 с, а в `pg_stat_activity` backend стал `idle`. Не замеряли.

## Открытые вопросы

- Отдельное соединение означает новый логин на каждую отмену. Если у источника SSH-туннель или медленная аутентификация, 2 с может не хватить. Протокольный CancelRequest это обходит, но для MySQL аналога нет. Какой таймаут берём?
- Сценарий с полностью занятым пулом не воспроизводили, сколько реально бывает занятых слотов у пользователей, не знаем.

## Текст для GitHub issue

Title: Database: cancelling a PostgreSQL/MySQL query waits for a free slot in the 4-connection pool (up to the 30 s connect timeout)

**Summary**

For non-read-only PostgreSQL/MySQL sources, Cancel sends `pg_cancel_backend` / `KILL QUERY` through a regular pool checkout. When the other pool slots are busy, the cancel waits up to `connection_timeout` (30 s default), and on timeout the error is swallowed and the statement keeps running on the server. The read-only path already uses a dedicated connection with a 2 s timeout. Code path confirmed by static review; the saturated-pool scenario was not reproduced.

**Mechanism**

1. PostgreSQL/MySQL pools have `max_size(4)` (`crates/ide-db/src/conn.rs:1017, 1157, 1222`), default timeout 30 s (`conn.rs:1028`). Slots are shared by the running statement, up to two manual-transaction sessions (`crates/ide-db/src/manual_session.rs:162`), console auto sessions, a retained result cursor and catalog/completion queries.
2. User presses Cancel on a long `UPDATE`. `run!` calls `pool.cancel_query(...)` (`conn.rs:2155-2159`; same in `crates/ide-db/src/conn/cursor.rs:247-250`).
3. For a non-`transaction_read_only` source, `cancel_query` calls `self.rows(&sql, 1)` (`conn.rs:1317`), which goes through `Held::acquire` and bb8 `get_owned()`.
4. With the other slots busy, this waits for up to 30 s. The UI keeps spinning; the server keeps running the statement and holding locks.
5. On bb8 timeout the error is ignored (`let _ =`), the statement is never cancelled, and the client connection is closed. PostgreSQL only notices a closed client when it next writes, so an `UPDATE` with no output keeps running.

The read-only branch (`conn.rs:1299-1315`) already opens a dedicated connection with a 2 s timeout ("all regular pool slots may be busy").

**Expected vs actual**

- Expected: Cancel returns within a couple of seconds and the server stops the statement.
- Actual: Cancel can wait up to 30 s and may silently fail to stop the statement.

**Proposed fix**

Use the dedicated-connection path (`p.inner.dedicated_connection()` with a short timeout) for every PostgreSQL and MySQL cancel, not only for read-only pools. Optionally use the PostgreSQL CancelRequest protocol (cancel key) to avoid a new login.

**How to verify**

Test with all 4 slots held (e.g. 3 manual sessions/cursors plus the statement): run `SELECT pg_sleep(60)`, cancel, assert the request returns within ~2 s and `pg_stat_activity` shows the backend idle. Not measured.

## Решение

- Решение: берём с поправкой
- Приоритет: P1, сложность S
- Что поправить в proposal перед apply:
  - Закреплённые автосессии используют `Held::acquire_own` (`console_session.rs:106`) и обычные слоты не занимают. Ограничение двух ручных транзакций относится только к PostgreSQL.
  - Отмену делать отдельным соединением и ограничить время всей операции, включая отправку SQL. Сохранить владение целевым соединением до конца отмены.
  - Риск средний: повторная авторизация и startup SQL при подключении.
- Порядок и зависимости: первым из трёх DB-change'ей (cancel, затем `review-data-db-first-page-undrained-stream`, затем BLOB из `review-data-minor-fixes`). Общий файл `conn.rs`; частично можно параллельно. Тесты: `ide-db/tests/integration/postgres.rs` и MySQL.
- Не проверено: продолжение конкретного `UPDATE` после отключения клиента; успешность отмены через медленный SSH-туннель.
