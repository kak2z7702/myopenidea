# Agent log: review-data-db-cancel-needs-pool-slot

## Worktree

- Path: `.worktrees/rv-db-cancel`
- Branch: `fix/review-db-cancel-pool` from `upstream/main` @ e47eaefab

## Upstream confirm (before fix)

- `cancel_query` in `conn.rs:1301-1321`: dedicated connection only when `Pool::Postgres` && `transaction_read_only`; else `self.rows(&sql, 1)` which uses `Held::acquire` / pool slot.
- Bug confirmed on upstream/main — not already fixed.

## Implementation plan

1. Route all Postgres/MySQL cancels through `dedicated_connection()` bounded to 2s (whole operation incl. SQL).
2. Keep read-only transaction `start_read_only` + ROLLBACK for PgBouncer path.
3. Integration tests: hold 3 slots + slow query on 4th; monitor via separate pool; assert cancel < ~4s.

## Before/after test runs

### `OPENIDEA_TEST_POSTGRES` / `OPENIDEA_TEST_MYSQL`

- Not set in this agent shell → integration tests `cancelling_with_every_pool_slot_held_returns_promptly` skip immediately (0.00s, `return Ok(())`).
- Docker unavailable (OrbStack daemon not running); could not start throwaway Postgres.
- Reverted `cancel_query` to upstream bug and recompiled: same skip — **before-fix failure not observed live**.

### With fix applied

- `cargo test -p ide-db --test integration cancelling_with_every_pool_slot_held_returns_promptly`: 2 passed (skipped).
- `cargo test -p ide-db`: 317 unit + 78 integration passed (17 ignored).
- `cargo fmt --all`: ok.
- `cargo clippy -p ide-db --all-targets -- -D warnings`: ok.

## Files changed (worktree only)

- `crates/ide-db/src/conn.rs` — `cancel_query` uses dedicated connection for all Postgres/MySQL.
- `crates/ide-db/tests/integration/postgres.rs` — new test.
- `crates/ide-db/tests/integration/mysql.rs` — new test.

## Unit test (no database)

- Commit `92c878569` on `fix/review-db-cancel-pool` (not pushed).
- Test: `conn::tests::cancel_query_does_not_take_a_pool_slot_when_every_slot_is_held`.
- Fake PostgreSQL on loopback fills both pool slots, then `cancel_query` must open one more connection and run `pg_cancel_backend` without waiting.
- Old path (`self.rows` / `Held::acquire`): **failed** — `cancel waited 3.0014065s` (0 passed, 1 failed). Fix restored after that run.
- Fixed code: that test passed. `cargo test -p ide-db`: 318 unit passed (7 ignored), 78 integration passed (17 ignored), 0 doc tests.
- `cargo fmt --all`: ok. `cargo clippy -p ide-db --all-targets -- -D warnings`: ok.
- Integration tests left unchanged. `agent-log.md` not committed.
