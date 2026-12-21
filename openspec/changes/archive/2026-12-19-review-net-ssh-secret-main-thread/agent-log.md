# Agent log — review-net-ssh-secret-main-thread

Worktree: `.worktrees/rv-ssh-secret` on branch `fix/review-ssh-secret-main-thread`.

## Setup

- Fetched `upstream/main`, created worktree (2025-12-19).
- Confirmed `ssh_set_secret`, `ssh_password_saved`, `ssh_needs_secret` still `sync` in `commands.snap` and `ops/ssh.rs`.
- Prior changes `review-core-fs-create-file-main-thread` and `review-data-http-history-main-thread` already on main (`fs_create_file`, `http_history*` in OFF_MAIN_THREAD).

## Tests

### Before fix

`cargo test -p openidea --test blocking_commands` — **FAILED**

```
synchronous commands run on the main thread: ["ssh_set_secret", "ssh_password_saved", "ssh_needs_secret"]
```

### After fix

| Command                                                                          | Result                                                                                                 |
| -------------------------------------------------------------------------------- | ------------------------------------------------------------------------------------------------------ |
| `cargo test -p openidea --test blocking_commands`                                | ok (1 passed)                                                                                          |
| `cargo test -p ide-ssh`                                                          | ok (67 lib + 28 session + 1 ignored)                                                                   |
| `cargo test -p ide-host --test integration ssh_terminal`                         | ok (5 passed)                                                                                          |
| `pnpm gen:bindings`                                                              | ok; `commands.snap` — 3 ssh_* lines sync→async; `src/bindings.ts` **unchanged**                        |
| `cargo test -p ide-host`                                                         | ok (full suite)                                                                                        |
| `cargo test -p openidea`                                                         | **1 unrelated failure**: `logging::tests::panic_record_names_thread_location_and_message` (283 passed) |
| `cargo fmt --all`                                                                | ok                                                                                                     |
| `cargo clippy -p ide-ssh -p ide-host -p openidea --all-targets -- -D warnings`   | ok                                                                                                     |
| `pnpm vitest run src/features/settings src/features/ssh src/features/deployment` | ok (112 files, 923 tests)                                                                              |

### Skipped

- macOS Keychain ACL manual check (not reproduced; no prompting ACL configured).
- `secret_async` unit test uses `#[cfg(test)] SshManager::with_saved` + `ThreadRecordingVault` — implemented (not skipped).

## Files changed

- `src-tauri/tests/blocking_commands.rs`
- `src-tauri/tests/commands.snap` (generated)
- `crates/ide-ssh/src/manager.rs`
- `crates/ide-host/src/ops/ssh.rs`
- `crates/ide-host/tests/integration/ssh_terminal.rs`
