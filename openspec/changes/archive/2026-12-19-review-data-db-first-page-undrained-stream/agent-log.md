# Agent log: review-data-db-first-page-undrained-stream

## Worktree

- Path: `.worktrees/rv-db-undrained`
- Branch: `fix/review-db-undrained-conn` from `upstream/main` @ `4bf760a84`
- Main workspace product code not edited.

## Confirm on new worktree (before fix)

- First page (`skip == 0`) bypasses the cursor path: `lib.rs` `paging && session.is_none() && (skip > 0 || protected)`.
- `drain` / `mssql_fetch` stop at `max_rows`, set `has_more`, drop the stream.
- `Pool::execute_from` and the selected-schema path in `run_paged` call `release_after`, which discards only when SQL opened a transaction.
- PostgreSQL `has_broken` checks a closed connection and a read-only transaction; MySQL unfinished check is always false; SQL Server `has_broken` is `conn.0.is_none()`. None detect a pending result.
- sqlx `9894985`: PostgreSQL and MySQL `ping` call `wait_until_ready()`, which reads leftover rows.
- bb8 `0.9.1`: `test_on_check_out` defaults to true, so checkout pings.
- SQL Server confirmed: Tiberius `0.13.0` `simple_query` calls `flush_stream()` first (`tiberius-0.13.0/src/client.rs`). Pool `is_valid` uses `simple_query("SELECT 1")`.
- Undrained connections are returned to the ordinary pool, including the selected-schema path. Proceeding with the first-stage fix.
- `review-data-db-cancel-needs-pool-slot` is already on this `upstream/main` (`a36a57570`, dedicated cancel connection). Left unchanged.

## Databases

- `OPENIDEA_TEST_POSTGRES`, `OPENIDEA_TEST_MYSQL`, `OPENIDEA_TEST_SQLSERVER` unset.
- Ports 5432 / 3306 / 1433 closed. Docker daemon not running.
- Live database test will not run. Unit test against a fake PostgreSQL: the pool must not reuse an undrained connection.

## Scope

- First stage: do not return an undrained ordinary-pool connection, including the selected-schema path.
- Pinned sessions (`manual_session`, console sessions that keep a connection): left unchanged; separate decision.
- No automatic `KILL QUERY` / `pg_cancel_backend` inside a user transaction.
- No cursor from the first page.
- Discard on `has_more` applies to PostgreSQL, MySQL and SQL Server. SQLite pool reuse is unchanged.

## Before the fix

`cargo test -p ide-db --lib undrained_first_page_is_not_reused_by_the_ordinary_pool -- --nocapture`

```
test conn::tests::undrained_first_page_is_not_reused_by_the_ordinary_pool ... FAILED
assertion `left == right` failed: the undrained connection was returned to the pool and reused
  left: 1
 right: 2
```

The next `SELECT 1` still returned `1` because checkout `ping` drained the leftover stream. The failing assertion is reuse of that connection.

Live PostgreSQL / MySQL / SQL Server tests did not run.

## After the fix

- Same unit test: `ok`. Next query returns `1`; the pool opens a new connection (`opened` 1 → 2). Selected-schema path via `DbManager::execute_from(..., Some("app"))` also opens a new connection after an unread first page.
- `cargo test -p ide-db`: 323 unit passed (7 ignored), 78 integration passed (17 ignored). One earlier integration flake (`sqlite_console_sessions::cancelling_rolls_back_and_the_next_statement_says_so`, `database is locked`) also failed on unmodified `upstream/main` in this environment and passed on rerun.
- `cargo fmt --all`: ok.
- `cargo clippy -p ide-db --all-targets -- -D warnings`: ok.

## Commit

- `c88ee1f915fe12b09e364d32f8c87413bd6590c6` on `fix/review-db-undrained-conn`
- Not pushed. No PR.

## Left out of this stage

- Pinned / manual-commit sessions: still keep the same connection after an unread first page. Needs a separate decision (cannot discard without ending the user transaction).
- Automatic `KILL QUERY` / `pg_cancel_backend` inside a user transaction.
- Cursor from the first page (could occupy all four pool slots).
- Live timing / Cancel-during-drain measurements on a real server.
