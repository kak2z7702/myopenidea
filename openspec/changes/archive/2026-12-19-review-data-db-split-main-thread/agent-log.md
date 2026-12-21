# Agent log: review-data-db-split-main-thread

## 2026-12-19

- Created worktree `.worktrees/rv-db-split` on branch `fix/review-db-split-main-thread` from `upstream/main` (`8d44b30ad`).
- Confirmed `db_statements` is still `pub fn` (sync) in `crates/ide-host/src/ops/db.rs`.
- Confirmed console preview in `src/features/database/console.tsx` drops a stale `dbStatements` response (`token !== run`) and does not cancel the in-flight parse.
- Parser optimisation of `split_with` is out of scope for this stage.
- Added `db_statements` to `OFF_MAIN_THREAD` so `blocking_commands` fails before the command is made async.
- Before the fix: `cargo test -p openidea --test blocking_commands` failed with `synchronous commands run on the main thread: ["db_statements"]`.
- Made `db_statements` async and ran the split through `blocking`. Added cooperative cancel checks in `split.rs` without changing UTF-16 offsets or the per-character parser layout. Parser memory optimisation was not done.
- Console preview now allocates a `RequestId`, passes it to `dbStatements`, and calls `cancelRequest` when a newer preview starts or the view is destroyed.
- After the fix: `blocking_commands` passed; `ide-db` split tests passed (37); `db_statements_respects_an_early_cancel` passed.
- `pnpm gen:bindings` updated `commands.snap` (`db_statements` sync → async) **and** `src/bindings.ts` (`dbStatements` gained `request: number | null`).
- Stopped without committing, as instructed when `src/bindings.ts` changes. Parser optimisation still not done. No PR.
- Parent confirmed the bindings change is required. Updated `store.ts` run/script callers to pass `null` for the request id.
- Console preview tests: 16 passed. Other console tests: 25 passed. `pnpm typecheck` passed.
- `blocking_commands` after the fix: passed. `cargo test -p ide-db`: 323 lib + 78 integration passed. `cargo test -p ide-host`: all passed.
- `cargo fmt --all` and `cargo clippy --workspace --all-targets -- -D warnings` passed after replacing `% 4096` with `is_multiple_of`.
- Committed `3cd32dc59` on `fix/review-db-split-main-thread`. Did not push. Did not open a PR. Parser optimisation still not done.

## 2026-12-19 (stage 2)

- Rebased `fix/review-db-split-main-thread` onto current `upstream/main` before the parser rewrite; no conflicts. Stage 1 became `49bf6c2c2`.
- Rewrote `split_with` as a single pass over `&str`. Removed `chars: Vec<(usize, char)>` and `u16_at: Vec<u32>`. Helpers now use byte offsets. UTF-16 is computed at statement boundaries from the statement start. `db_statements` stayed `async` with the same signature.
- Existing `split.rs` tests kept the same expectations. Added `a_large_script_keeps_statement_text_and_utf16_offsets` (2500 mixed ASCII/non-BMP statements, nested comments, MySQL `DELIMITER`, and `statements_in` of the whole script).
- After the rewrite: `cargo test -p ide-db` 325 lib + 78 integration passed. `cargo test -p ide-host` passed (lib 1210; plugins 237). `cargo test -p openidea --test blocking_commands` passed. Console preview tests: 16 passed. `pnpm typecheck` passed. `cargo fmt --all` passed. `cargo clippy -p ide-db -p ide-host --all-targets -- -D warnings` passed.
- Committed `188be6acf` (`perf(db): split SQL scripts without per-character tables`). Did not push. Did not open a PR. The two per-character vectors are gone. `mysql_guard` still builds its own `Vec<char>`.
