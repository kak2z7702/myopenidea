# Agent log — review-net-minor-fixes item 2

Worktree: `.worktrees/rv-ssh-forwards` on branch `fix/review-ssh-stale-forwards`.
Commit: `eca4d6937483581a7eddf162b9248fdba2fdbd78`.
Did not push. Did not open a PR. Items 1, 3 and 4 were not implemented. `review-net-ssh-secret-main-thread` was already on `upstream/main`; the secret-store path was not redone.

## Setup

- Fetched `upstream/main`. Branch and worktree did not exist.
- Created `.worktrees/rv-ssh-forwards` from `upstream/main` (`f0e77914e`).
- Confirmed the bug on that tree: `SshManager::set_configs` only `sessions.lock().remove(&o.id)` and did not stop `LocalForward` listeners. Listeners abort only in `Drop for Session`.

## Tests

### Before fix

`cargo test -p ide-ssh --test session changing_ssh_config_stops_stale_local_forwards -- --nocapture` — **FAILED**

```
thread 'changing_ssh_config_stops_stale_local_forwards' panicked at crates/ide-ssh/tests/session.rs:974:6:
the old LocalForward listener is gone while the holder still has the session: Elapsed(())
test changing_ssh_config_stops_stale_local_forwards ... FAILED
test result: FAILED. 0 passed; 1 failed; 0 ignored; 0 measured; 28 filtered out; finished in 3.62s
```

### After fix

| Command                                                                                              | Result                               |
| ---------------------------------------------------------------------------------------------------- | ------------------------------------ |
| `cargo test -p ide-ssh --test session changing_ssh_config_stops_stale_local_forwards -- --nocapture` | ok (1 passed)                        |
| `cargo test -p ide-ssh`                                                                              | ok (67 lib + 29 session + 1 ignored) |
| `cargo fmt --all`                                                                                    | ok                                   |
| `cargo clippy -p ide-ssh --all-targets -- -D warnings`                                               | ok                                   |

## Fix

- Stop only configuration `LocalForward` / `RemoteForward`s. Dynamic `forward_remote` leases stay. The held session stays open.
- `set_configs` retires a changed or removed session: abort listeners, cancel config remote forwards, wait until the local port is free.
- `session()` waits for that retirement, discards a connect that raced with `set_configs`, and binds only after the old port is free.

## Files changed

- `crates/ide-ssh/src/manager.rs`
- `crates/ide-ssh/src/session.rs`
- `crates/ide-ssh/tests/session.rs`

## Not touched

- Item 1: `put_with_progress` / `.part` cleanup
- Item 3: daemon log rotation
- Item 4: `$/cancelRequest`
- Secret-store / `secret_async` behaviour from `review-net-ssh-secret-main-thread`
- Main workspace product code
- `.worktrees/rv-settings-keychain` and other existing worktrees

# Agent log — review-net-minor-fixes item 1

Worktree: `.worktrees/rv-server-upload` on branch `fix/review-server-binary-upload`.
Commit: `47961ec5afb78a6fcb0e7cc808d378197d7a67fb`.
Did not push. Did not open a PR. Items 2, 3 and 4 were not implemented (item 2 already merged elsewhere).

## Setup

- Fetched `upstream/main`. Branch and worktree did not exist.
- Created `.worktrees/rv-server-upload` from `upstream/main` (`f7626a8e3`).
- Confirmed the bug by code read and test: `put_with_progress` gzip-compressed synchronously in an `async fn`; `put_gzip_with_progress` returned on error without `rm -f` for the remote `.part`. Post-install cleanup did not remove stale `*.part` in the build directory.

## Tests

### Before fix

`cargo test -p ide-ssh --test session a_failed_upload_removes_its_own_partial_file -- --nocapture` — **FAILED**

```
thread 'a_failed_upload_removes_its_own_partial_file' panicked at crates/ide-ssh/tests/session.rs:807:5:
expected rm of the failed upload's .part, got: ["sh -c 'mkdir -p /home/dev/.openidea/server/0.1.60/build && gzip -dc > /home/dev/.openidea/server/0.1.60/build/openidea-server.4242-99.part'"]
test a_failed_upload_removes_its_own_partial_file ... FAILED
test result: FAILED. 0 passed; 1 failed; 0 ignored; 0 measured; 29 filtered out; finished in 0.35s
```

Gzip-on-async-worker: not asserted with a timing test; compression moved to `spawn_blocking` per proposal.

### After fix

| Command                                                                                            | Result                               |
| -------------------------------------------------------------------------------------------------- | ------------------------------------ |
| `cargo test -p ide-ssh --test session a_failed_upload_removes_its_own_partial_file -- --nocapture` | ok (1 passed)                        |
| `cargo test -p openidea stale_server_parts_cleanup_drops_only_old_parts -- --nocapture`            | ok (1 passed)                        |
| `cargo test -p ide-ssh`                                                                            | ok (67 lib + 30 session + 1 ignored) |
| `cargo fmt --all`                                                                                  | ok                                   |
| `cargo clippy -p ide-ssh --all-targets -- -D warnings`                                             | ok                                   |
| `cargo clippy -p openidea --all-targets -- -D warnings`                                            | ok                                   |

## Fix

- `put_with_progress`: gzip in `tokio::task::spawn_blocking`.
- `put_gzip_with_progress`: best-effort `rm -f <remote>` on upload failure (SSH drop does not guarantee immediate cleanup).
- `ensure_server`: post-install `find` removes only `.part` files older than 30 minutes, excluding the current install's temp name so a parallel window's upload is not deleted.

## Files changed

- `crates/ide-ssh/src/session.rs`
- `crates/ide-ssh/tests/session.rs`
- `src-tauri/src/remote_dev.rs`

## Not touched

- Item 2: SSH `LocalForward` stale forwards (`set_configs` / `stop_forwards`)
- Item 3: daemon log rotation
- Item 4: `$/cancelRequest` handling
- Main workspace product code
- `.worktrees/rv-mcp-settings` and other existing worktrees

## Review follow-up

Grok review of `fix/review-server-binary-upload` asked for cleanup on write/eof errors.
Worktree: `.worktrees/rv-server-upload` on branch `fix/review-server-binary-upload`.
New commit: `b1c5664876b87903345a36b26b0a372ba0b5b60c`.
Did not push. Did not open a PR. Did not amend `47961ec5a`.

### Findings

- `process.write(chunk)` returning `Err` left via `?` and skipped `remove_remote_file`.
- `process.eof()` returning `Err` left via `?` and skipped `remove_remote_file`.

### Tests

#### Before fix

`cargo test -p ide-ssh --lib a_write_or_eof_failure_removes_its_own_partial_file -- --nocapture` — **FAILED**

```
thread 'session::tests::a_write_or_eof_failure_removes_its_own_partial_file' panicked at crates/ide-ssh/src/session.rs:1424:13:
timed out waiting for rm -f, got: ["sh -c 'mkdir -p /home/dev/.openidea/server/0.1.60/build && gzip -dc > /home/dev/.openidea/server/0.1.60/build/openidea-server.writefail-4242-99.part'"]
test session::tests::a_write_or_eof_failure_removes_its_own_partial_file ... FAILED
test result: FAILED. 0 passed; 1 failed; 0 ignored; 0 measured; 67 filtered out; finished in 2.03s
```

#### After fix

| Command                                                                                            | Result                               |
| -------------------------------------------------------------------------------------------------- | ------------------------------------ |
| `cargo test -p ide-ssh --lib a_write_or_eof_failure_removes_its_own_partial_file -- --nocapture`   | ok (1 passed)                        |
| `cargo test -p ide-ssh --test session a_failed_upload_removes_its_own_partial_file -- --nocapture` | ok (1 passed)                        |
| `cargo test -p ide-ssh --test session upload_reports_a_command_that_stops_reading -- --nocapture`  | ok (1 passed)                        |
| `cargo test -p ide-ssh`                                                                            | ok (68 lib + 30 session + 1 ignored) |
| `cargo test -p openidea stale_server_parts_cleanup_drops_only_old_parts -- --nocapture`            | ok (1 passed)                        |
| `cargo fmt --all`                                                                                  | ok                                   |
| `cargo clippy -p ide-ssh --all-targets -- -D warnings`                                             | ok                                   |

### Fix

- `put_gzip_with_progress`: every error after spawn, including write and eof, runs `rm -f` for this upload's remote path only.
- Gzip stays in `spawn_blocking`. SSH forward behaviour was left unchanged.

### Files changed

- `crates/ide-ssh/src/session.rs`

# Agent log — review-net-minor-fixes item 3

Worktree: `.worktrees/rv-daemon-log` on branch `fix/review-daemon-log-rotate`.
Did not push. Did not open a PR. Items 1, 2 and 4 were not implemented (item 2 already merged elsewhere; item 1 is separate in `.worktrees/rv-server-upload`).

## Setup

- Fetched `upstream/main`. Branch and worktree did not exist.
- Created `.worktrees/rv-daemon-log` from `upstream/main` (`4bf760a84`).
- Confirmed the bug on that tree: `connect_or_spawn` returns `Ok(Some(stream))` at line 289 before the log file is opened, so rotation only before spawn cannot bound a long-lived daemon log. A reattach hits that early return.

## Tests

### Before fix

`cargo test -p ide-host --test integration daemon_log_rotates_while_the_daemon_stays_up -- --nocapture` — **FAILED**

```
thread 'remote_daemon::daemon_log_rotates_while_the_daemon_stays_up' (6013247) panicked at crates/ide-host/tests/integration/remote_daemon.rs:58:5:
timed out waiting for daemon log rotation
test remote_daemon::daemon_log_rotates_while_the_daemon_stays_up ... FAILED
test result: FAILED. 0 passed; 1 failed; 0 ignored; 0 measured; 727 filtered out; finished in 26.13s
```

### After fix

| Command                                                                                                 | Result        |
| ------------------------------------------------------------------------------------------------------- | ------------- |
| `cargo test -p ide-host --test integration daemon_log_rotates_while_the_daemon_stays_up -- --nocapture` | ok (1 passed) |
| `cargo test -p ide-host --lib rotate_daemon_log_keeps_one_backup -- --nocapture`                        | ok (1 passed) |
| `cargo test -p ide-host --lib daemon::tests -- --nocapture`                                             | ok (4 passed) |
| `cargo fmt --all`                                                                                       | ok            |
| `cargo clippy -p ide-host --all-targets -- -D warnings`                                                 | ok            |

## Fix

- Default limit 10 MiB (`OPENIDEA_DAEMON_LOG_MAX_BYTES` overrides); keep one `.1` backup.
- Rotate before spawn (oversized stale file) and on the daemon idle tick while running (`dup2` stderr to a fresh truncated file).
- Pass `OPENIDEA_DAEMON_LOG` (and max-bytes when set) into the `--daemon` child.

## Files changed

- `crates/ide-host/Cargo.toml`
- `crates/ide-host/src/daemon.rs`
- `crates/ide-host/tests/integration/remote_daemon.rs`

## Not touched

- Item 1: server binary upload / `.part` cleanup (`session.rs`, `remote_dev.rs`)
- Item 2: SSH stale `LocalForward` listeners
- Item 4: `$/cancelRequest` handling
- Main workspace product code
- `.worktrees/rv-server-upload` and other existing worktrees
