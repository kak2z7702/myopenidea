# Agent log — review-data-http-history-main-thread

## Step 1 — upstream/main check

- Worktree: `.worktrees/rv-http-history`, branch `fix/review-http-history-main-thread` @ `e47eaefab`
- `fs_create_file` already in `OFF_MAIN_THREAD` (fs-create-file fix landed on main)
- `http_history`, `http_history_get`, `http_history_clear` still sync in `ops/http.rs` and `commands.snap:465-467`

## Step 2 — implementation

- Added `http_history`, `http_history_clear`, `http_history_get` to `OFF_MAIN_THREAD`
- Converted three commands in `ops/http.rs` to `async` + `blocking(...)`, cloning `Arc<History>` before pool
- `pnpm gen:bindings`: `commands.snap` flipped three lines sync→async; `src/bindings.ts` unchanged

## Step 3 — verification

| Step                                                                | Result                                                                                        |
| ------------------------------------------------------------------- | --------------------------------------------------------------------------------------------- |
| `cargo test -p openidea --test blocking_commands` (before)          | FAILED — `["http_history", "http_history_clear", "http_history_get"]`                         |
| `cargo test -p openidea --test blocking_commands` (after)           | ok: 1 passed                                                                                  |
| `cargo test -p ide-host --test integration rpc`                     | ok: 9 passed                                                                                  |
| `cargo test -p ide-host`                                            | 1 failed: `workspaces::java_launch_builds_the_owning_workspace_reactor` (env/Java, unrelated) |
| `cargo test -p openidea`                                            | ok: 292 passed (284 lib + 5 main + 1 blocking + 2 export), 2 ignored                          |
| `cargo fmt --all`                                                   | ok                                                                                            |
| `cargo clippy -p ide-host -p openidea --all-targets -- -D warnings` | ok                                                                                            |
| `pnpm vitest run src/features/http-client`                          | ok: 427 passed (33 files)                                                                     |
