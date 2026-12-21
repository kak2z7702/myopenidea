# Agent log — review-core-settings-get-keychain-main-thread

Worktree: `.worktrees/rv-settings-keychain` on branch `fix/review-settings-keychain`.

## Setup

- Fetched `upstream/main` (`2f2af7052`). Created worktree; branch and path did not already exist.
- Read `proposal.md`. `design.md` and `tasks.md` are absent. Followed the decided fix in the proposal and the apply request.
- Confirmed on the new worktree: `settings_get`, `settings_get_global`, and `settings_set` are `sync` in `src-tauri/tests/commands.snap`. `settings_get` is `desktop_body = sync`; `settings_set` is `desktop_body = sync` and joins a worker from the caller; `settings_get_global` is a sync derived command. macOS `Destroyed` in `lib.rs` and `window_groups::restore` call `settings_get`.
- Password-cache vault test is not the decided test: the apply decision rejects a permanent password cache. Using `blocking_commands` instead.
- Did not start `review-core-sync-commands-main-thread`. Did not edit agent MCP settings commands. Did not redo `review-net-ssh-secret-main-thread`.

## Tests

### Before fix

`cargo test -p openidea --test blocking_commands` — **FAILED** (cold build 23m 29s)

```
synchronous commands run on the main thread: ["settings_get", "settings_get_global", "settings_set"]
```

### After fix

| Command                                                             | Result                                                                                                                                                                                                                                                                    |
| ------------------------------------------------------------------- | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| `cargo test -p openidea --test blocking_commands`                   | ok (1 passed)                                                                                                                                                                                                                                                             |
| `cargo test -p ide-host --lib ops::project::tests`                  | ok (2 passed)                                                                                                                                                                                                                                                             |
| `cargo test -p ide-host --test proxy`                               | ok (1 passed)                                                                                                                                                                                                                                                             |
| `pnpm gen:bindings`                                                 | ok; `commands.snap` — 3 settings lines sync→async; `src/bindings.ts` **unchanged**                                                                                                                                                                                        |
| `cargo test -p ide-host`                                            | first run: 2 unrelated `mcp_secrets` failures; second run: integration ok, unrelated `plugins::input_mode_changed_does_not_wake_or_activate_unsubscribed_plugins` failure. Isolated reruns of those tests passed; `cargo test -p ide-host --test plugins` then 233 passed |
| `cargo test -p openidea`                                            | **1 unrelated failure**: `logging::tests::panic_record_names_thread_location_and_message` (288 passed). Isolated rerun passed. `--test blocking_commands --test export_bindings` ok                                                                                       |
| `cargo fmt --all`                                                   | ok                                                                                                                                                                                                                                                                        |
| `cargo clippy -p ide-host -p openidea --all-targets -- -D warnings` | ok                                                                                                                                                                                                                                                                        |

### Unrelated failures

- `mcp_secrets::user_server_values_stay_out_of_the_user_settings` and `mcp_secrets::a_projects_own_values_stay_in_its_file`: failed once during the full `ide-host` suite (secret found in Local History blobs); passed on isolated rerun. These tests do not call `settings_get` / `settings_set`. MCP settings commands were not edited.
- `plugins::input_mode_changed_does_not_wake_or_activate_unsubscribed_plugins`: failed once (`instances` 2 vs 1); passed isolated and on a full plugins rerun.
- `logging::tests::panic_record_names_thread_location_and_message`: failed during parallel `openidea` lib tests because another test's panic (`macos::tests::tab_selection_restores_the_previous_state_on_return_and_unwind`) landed in the captured record; passed isolated. Same unrelated failure recorded on `review-net-ssh-secret-main-thread`.

### Skipped

- Sleeping call-counting Vault test: not the decided test after the password-cache rejection.
- Manual Instruments / three-window hang check.
- App launch / GUI verification.
- Windows WebView2 stack-size check for `settings_set` (proposal open question; `spawn_blocking` keeps a fresh 2 MiB stack).
- Did not commit this log. Did not push. Did not open a PR.

## Commit

- `c5a770e31cb7cbfc4b9fad80c2a260bde0c7dc31` on `fix/review-settings-keychain`
- Branch is ahead 1, behind 7 of `upstream/main` (upstream moved after the worktree was created). Did not rebase.

## Files changed

- `crates/ide-host/src/ops/project.rs`
- `src-tauri/src/commands/app.rs`
- `src-tauri/src/lib.rs`
- `src-tauri/src/window_groups.rs`
- `src-tauri/tests/blocking_commands.rs`
- `src-tauri/tests/commands.snap` (generated)
- Call sites that invoke the now-async host functions: `crates/ide-host/tests/proxy.rs`, `plugin_project_structure.rs`, `settings_file_watch.rs`, `roslyn_hints.rs`, `language_smoke.rs`, `project_smoke.rs`
