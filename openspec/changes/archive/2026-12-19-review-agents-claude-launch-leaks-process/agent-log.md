# agent-log: review-agents-claude-launch-leaks-process

Worktree: `/Users/alex/GolandProjects/myopenidea/.worktrees/rv-claude-launch`
Branch: `fix/review-claude-launch-leak` (from `upstream/main` @ e47eaefab)

## Confirmed bug on upstream/main

`Session::launch` (`mod.rs` ~1019–1026) returned `Err` after `cli.launch` without cancelling `io.kill` or calling `proc.end()`. `st.proc` is set only after a successful `initialize`. `Drop for Session` kills nothing when `proc` was never stored.

## Before fix — test failure

```text
cargo test -p ide-agent a_failed_initialize_cancels_the_process -- --nocapture

thread 'native::claude::tests::a_failed_initialize_cancels_the_process' panicked at crates/ide-agent/src/native/claude/tests.rs:2033:10:
the process kill token was cancelled after a failed launch: Elapsed(())
test native::claude::tests::a_failed_initialize_cancels_the_process ... FAILED

test result: FAILED. 0 passed; 1 failed; 0 ignored; 0 measured; 843 filtered out; finished in 5.77s
```

## Fix

- Added `LaunchGuard` after successful `cli.launch`: on drop, calls `kill.cancel()` and `proc.end()` unless disarmed.
- `guard.disarm()` after `st.proc = Some(proc.clone())`.
- `drop(guard)` explicitly before recursive `refused_root` retry.

## After fix — test pass

```text
cargo test -p ide-agent a_failed_initialize_cancels_the_process -- --nocapture

test native::claude::tests::a_failed_initialize_cancels_the_process ... ok
test result: ok. 1 passed; 0 failed; 0 ignored; 0 measured; 843 filtered out; finished in 0.71s
```

## Checks run (worktree `target/`)

| Command                                                  | Result           |
| -------------------------------------------------------- | ---------------- |
| `cargo test -p ide-agent`                                | pass (844 tests) |
| `cargo fmt --all`                                        | pass             |
| `cargo clippy -p ide-agent --all-targets -- -D warnings` | pass             |

## Files changed

- `crates/ide-agent/src/native/claude/mod.rs` — `LaunchGuard`, wired in `Session::launch`
- `crates/ide-agent/src/native/claude/tests.rs` — `a_failed_initialize_cancels_the_process`

## Not verified

- Runtime GUI / Tauri MCP
- Silent stdout (60 s `CONTROL_TIMEOUT`) path — test uses `subtype: "error"` only
- Live `claude` process leak reproduction
