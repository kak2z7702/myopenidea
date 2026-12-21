# Agent log — review-agents-mcp-settings-main-thread

Worktree: `.worktrees/rv-mcp-settings` on branch `fix/review-mcp-settings-main-thread`.

## Setup

- Fetched `upstream/main` (`332ef9ed9`). Created worktree; branch and path did not already exist.
- Read `proposal.md`. `design.md` and `tasks.md` are absent. Followed the decided fix in the proposal and the apply request.
- Confirmed on the new worktree: `agent_mcp_list`, `agent_mcp_save`, `agent_mcp_save_json`, `agent_mcp_set_enabled`, `agent_mcp_remove`, and `agent_mcp_import` are `sync` in `src-tauri/tests/commands.snap` and `pub fn` in `crates/ide-host/src/ops/agent.rs`. `agent_mcp_import_selected` and `agent_mcp_test` are already `async` and call `update_mcp_maps` / `mcp_maps`.
- `AgentSecrets::get` still does not cache a missing value (`agent_secrets.rs`). Discovery cache is out of scope. No permanent miss cache added.
- Process-wide settings write lock is in `ide-workspace` `SettingsStore::set_segments` (`static WRITES`). Left unchanged.
- Did not start `review-core-sync-commands-main-thread`. Did not edit `ops/run.rs` or `mcp/run`.

## Tests

### Before fix

Added the six MCP commands to `src-tauri/tests/blocking_commands.rs`, then ran the test on the unfixed commands.

`cargo test -p openidea --test blocking_commands` — **FAILED** (cold build 26m 08s)

```
synchronous commands run on the main thread: ["agent_mcp_list", "agent_mcp_save", "agent_mcp_save_json", "agent_mcp_set_enabled", "agent_mcp_remove", "agent_mcp_import"]
```

### After fix

| Command                                                             | Result                                                                                                                                                                                                                                     |
| ------------------------------------------------------------------- | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------ |
| `cargo test -p openidea --test blocking_commands`                   | ok (1 passed)                                                                                                                                                                                                                              |
| `cargo test -p ide-host --test integration mcp`                     | 119 passed, 1 ignored; **1 unrelated flake**: `mcp_secrets::a_projects_own_values_stay_in_its_file`. Isolated rerun passed                                                                                                                 |
| `pnpm gen:bindings`                                                 | ok; `commands.snap` — 6 MCP lines sync→async; `src/bindings.ts` **unchanged**                                                                                                                                                              |
| `cargo test -p ide-host`                                            | lib ok (1204 passed). Integration: **1 unrelated failure** `unity::pipeline_test_run_emits_progress_and_publishes_failures`. Isolated rerun passed                                                                                         |
| `cargo test -p openidea`                                            | first run: **1 unrelated failure** `logging::tests::panic_record_names_thread_location_and_message` (291 passed). Isolated rerun passed. `cargo test -p openidea --tests` then ok (lib 292, bin 6, blocking_commands 1, export_bindings 2) |
| `cargo fmt --all`                                                   | ok                                                                                                                                                                                                                                         |
| `cargo clippy -p ide-host -p openidea --all-targets -- -D warnings` | ok                                                                                                                                                                                                                                         |

### Unrelated failures

- `mcp_secrets::a_projects_own_values_stay_in_its_file`: failed once during the focused `mcp` filter (secret found in Local History blobs under `data/history`); passed on isolated rerun. Same flake recorded on `review-core-settings-get-keychain-main-thread`.
- `unity::pipeline_test_run_emits_progress_and_publishes_failures`: failed once (`The Unity Editor disconnected: Invalid or oversized Unity Pipeline response`); passed isolated. Unrelated to MCP settings commands.
- `logging::tests::panic_record_names_thread_location_and_message`: failed during parallel `openidea` lib tests because another test's panic (`macos::tests::tab_selection_restores_the_previous_state_on_return_and_unwind`) landed in the captured record; passed isolated. Same unrelated failure recorded on `review-core-settings-get-keychain-main-thread`.

### Skipped

- Permanent miss cache for `AgentSecrets` (proposal original; decided against).
- `discover_plugins` cache (separate change).
- `pnpm perf` / manual main-thread trace.
- App launch / GUI verification.
- Did not commit this log. Did not push. Did not open a PR.

## Commit

- `cb2a9088452a39051d6cdb3e3b1af168fe23e7b6` on `fix/review-mcp-settings-main-thread`
- Branch is ahead 1, behind 16 of `upstream/main` (upstream moved after the worktree was created). Did not rebase. Did not push. Did not open a PR.

## Files changed

- `crates/ide-host/src/ops/agent.rs`
- `crates/ide-host/tests/integration/mcp.rs`
- `crates/ide-host/tests/integration/mcp_secrets.rs`
- `crates/ide-host/tests/integration/agent_mcp.rs` (call sites of the now-async commands; required for `cargo test -p ide-host`)
- `src-tauri/tests/blocking_commands.rs`
- `src-tauri/tests/commands.snap` (generated)
