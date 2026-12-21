# Item 3 — Descendant output after exit holds run/terminal open

Worktree: `.worktrees/rv-run-drain` (`fix/review-run-drain-deadline`)

## Change

At the start of each output-pump loop iteration in `crates/ide-run/src/process.rs` and `crates/ide-terminal/src/lib.rs`, break when `drain_deadline` has passed (`EXIT_DRAIN`: 500 ms runs, 250 ms terminals). Final flush, terminal budget release, and run stop group-wait unchanged.

## Before fix

`process::tests::drain_deadline_finishes_the_pump_while_output_keeps_arriving`:

```
test process::tests::drain_deadline_finishes_the_pump_while_output_keeps_arriving ... FAILED
RunExited did not arrive within 2s
finished in 2.01s
```

`tests::drain_deadline_finishes_the_pump_while_output_keeps_arriving`:

```
test tests::drain_deadline_finishes_the_pump_while_output_keeps_arriving ... FAILED
TerminalExited did not arrive within 2s
finished in 2.01s
```

Integration `process::descendant_output_after_exit_does_not_hold_run_open` (`sh -c '(yes) & exit 0'`): passed in ~0.64s on this host without the fix (SIGHUP usually stops `yes` before the queue stays full; regression covered by the pump unit test).

Integration `tests::descendant_output_after_exit_does_not_hold_terminal_open`: passed in ~0.01s without the fix on this host (PTY session).

## After fix

| Test                                                                                     | Result                                                                                                      | Time  |
| ---------------------------------------------------------------------------------------- | ----------------------------------------------------------------------------------------------------------- | ----- |
| `ide-run` `process::tests::drain_deadline_finishes_the_pump_while_output_keeps_arriving` | ok                                                                                                          | 0.52s |
| `ide-run` `process::descendant_output_after_exit_does_not_hold_run_open`                 | ok                                                                                                          | 0.65s |
| `ide-terminal` `tests::drain_deadline_finishes_the_pump_while_output_keeps_arriving`     | ok                                                                                                          | 0.25s |
| `cargo test -p ide-terminal`                                                             | 51 passed                                                                                                   | —     |
| `cargo test -p ide-run`                                                                  | 229 passed, 1 failed (`java_cmdline::pathing_jar_runs_with_a_local_jdk` — missing local `javac`, unrelated) | —     |
| `cargo fmt --all`                                                                        | ok                                                                                                          | —     |
| `cargo clippy -p ide-run -p ide-terminal --all-targets -- -D warnings`                   | ok                                                                                                          | —     |

## Scope

Items 1, 2, 4, 5, 6, 7, 8 not touched. No PID fallback or reattach-tap changes.

---

## Grok review follow-up — Windows `true` in drain deadline test

Branch: `fix/review-run-drain-deadline`  
Prior commit: `030390667`  
New commit: `eee2a4ecb` (`test(run): don't spawn true in the drain deadline test`)

### Change

`process::tests::successful_child_status()` spawns `cmd /C exit 0` on Windows and `true` elsewhere so the producer thread sends `Msg::Exited` instead of panicking.

### Verification (`CARGO_TARGET_DIR=target`)

| Command                                                                | Result                                                                                                      |
| ---------------------------------------------------------------------- | ----------------------------------------------------------------------------------------------------------- |
| `cargo test -p ide-run drain_deadline`                                 | 1 passed (0.52s)                                                                                            |
| `cargo test -p ide-run`                                                | 229 passed, 1 failed (`java_cmdline::pathing_jar_runs_with_a_local_jdk` — missing local `javac`, unrelated) |
| `cargo test -p ide-terminal drain_deadline`                            | 1 passed (0.25s)                                                                                            |
| `cargo test -p ide-terminal`                                           | 51 passed, 1 ignored                                                                                        |
| `cargo fmt --all`                                                      | ok                                                                                                          |
| `cargo clippy -p ide-run -p ide-terminal --all-targets -- -D warnings` | ok                                                                                                          |

Not pushed. Not opened as PR.

---

## Item 2 — Bare-pid kill fallback after the process group is gone

Worktree: `.worktrees/rv-run-pid-reuse` (`fix/review-run-pid-reuse`)  
Commit: `3ea1ed666` (`fix(run): don't signal a pid after its process group is gone`)

### Confirmed

On `upstream/main` (`672185265`), `ide-run` `kill_tree` still fell back to `kill(pid)` when `kill(-pid)` failed, and the terminal reaper still sent both `kill(-pid, SIGKILL)` and `kill(pid, SIGKILL)` after `KILL_GRACE` (1500 ms). Item 3 drain-deadline checks were already on this base.

### Change

- Removed the bare-pid fallback in run `kill_tree` and in the terminal reaper. Only the process group is signaled.
- Kill and group-wait paths re-read `entry.pid` so a `run_followup` pid swap is not missed, and `kill_tree` holds the pid lock across the signal.
- Did not add a "leader reaped" `AtomicBool`. Did not change the drain deadline. Did not start `review-run-reattach-keeps-output-taps`.

### Before fix

`process::tests::kill_tree_does_not_signal_a_pid_after_its_group_is_gone`:

```
test process::tests::kill_tree_does_not_signal_a_pid_after_its_group_is_gone ... FAILED
kill_tree signaled pid 4234 after its process group was gone: [(-4234, 9), (4234, 9)]
```

`process::tests::kill_tree_uses_the_pid_run_followup_stored`:

```
test process::tests::kill_tree_uses_the_pid_run_followup_stored ... FAILED
kill_tree signaled the reaped build pid 4235: [(-4235, 9), (4235, 9)]
```

`tests::force_kill_does_not_signal_a_pid_after_its_group_is_gone`:

```
test tests::force_kill_does_not_signal_a_pid_after_its_group_is_gone ... FAILED
force_kill_group signaled pid 6006 after its process group was gone: [(-6006, 9), (6006, 9)]
```

### After fix

| Command                                                                                     | Result                                                                                                                                                                             |
| ------------------------------------------------------------------------------------------- | ---------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| `cargo test -p ide-run --lib kill_tree_`                                                    | 2 passed                                                                                                                                                                           |
| `cargo test -p ide-terminal --lib force_kill_does_not_signal_a_pid_after_its_group_is_gone` | 1 passed                                                                                                                                                                           |
| `cargo test -p ide-run --no-fail-fast`                                                      | lib: 231 passed, 1 failed (`java_cmdline::pathing_jar_runs_with_a_local_jdk` — `/usr/bin/javac` exists but reports no Java Runtime, unrelated); integration: 194 passed, 6 ignored |
| `cargo test -p ide-terminal`                                                                | 52 passed, 1 ignored                                                                                                                                                               |
| `cargo fmt --all`                                                                           | ok                                                                                                                                                                                 |
| `cargo clippy -p ide-run -p ide-terminal --all-targets -- -D warnings`                      | ok                                                                                                                                                                                 |

### What the tests do not prove

The tests record `kill(2)` targets after the leader is reaped and the group is gone. They fail if the fallback still signals the bare pid. They do not prove that the OS reused that pid, or that an unrelated live process would have been killed. They also do not exercise the waiter/`EXIT_DRAIN` window through `ProcessManager` / `TerminalManager`; they call the kill helpers directly.

### Scope

Items 1, 3, 4, 5, 6, 7, 8 not touched. Drain deadline from merged item 3 left as-is. No reattach-tap changes.

Not pushed. Not opened as PR. Log not committed.

---

# Item 8 — Joined install loses result when event queue fills

Worktree: `.worktrees/rv-install-join` (`fix/review-install-join-result`)  
Commit: `d6494e527` (`fix(tools): keep joined install listeners when the event queue is full`)

## Confirmed

On `upstream/main` (`08cd76e6a`), `InstallSlot::broadcast` still removed subscribers on `TrySendError::Full` via `retain(|tx| tx.try_send(..).is_ok())`.

## Change

In `crates/ide-tools/src/lib.rs` only: on `TrySendError::Full`, keep the subscriber and skip the event; remove only on `TrySendError::Disconnected`.

## Before fix

`tests::joined_install_survives_a_full_event_queue`:

```
thread 'tests::joined_install_survives_a_full_event_queue' panicked at crates/ide-tools/src/tests.rs:469:6:
called `Result::unwrap()` on an `Err` value: IdeError { kind: Internal, message: "install finished without a result", data: None }
test tests::joined_install_survives_a_full_event_queue ... FAILED
test result: FAILED. 0 passed; 1 failed; 0 ignored; 0 measured; 223 filtered out; finished in 0.47s
```

## After fix

| Command                                                              | Result                |
| -------------------------------------------------------------------- | --------------------- |
| `cargo test -p ide-tools joined_install_survives_a_full_event_queue` | ok (0.51s)            |
| `cargo test -p ide-tools`                                            | 223 passed, 1 ignored |
| `cargo fmt --all`                                                    | ok                    |
| `cargo clippy -p ide-tools --all-targets -- -D warnings`             | ok                    |

## Scope

Items 1, 2, 3, 4, 5, 6, 7 not touched. `process.rs` not modified. Main workspace product code not edited.

Not pushed. Not opened as PR. Log not committed.

---

# Item 1 — `run_collect` / `run_quiet` wait for pipe EOF after the tool exits

Worktree: `.worktrees/rv-run-eof` (`fix/review-run-collect-eof`)  
Commit: `ef9f98010` (`fix(tools): stop waiting for pipe EOF after a tool exits`)

## Confirmed

On `upstream/main` (`08cd76e6a`):

- `run_collect` called `try_wait` only after both readers disconnected.
- `run_quiet` spawned without `own_group` and joined reader threads with no bound.
- `CliTool::run` waited for the child independently, then joined readers with no bound.
- `CliTool::stream` finished only after both pipes closed.

## Change

- Check child exit independently of the data stream.
- After exit, drain for an absolute 1s deadline even if a descendant keeps writing.
- Snapshot bytes already read; do not join blocked readers.
- `run_quiet` now uses `own_group`, so timeout `kill_tree` reaches grandchildren.
- Same drain rule in `ide-core/cli_process.rs` for `run` and `stream`.

## Before fix

Tests bounded at 3s so `cargo test` could not hang. Descendant: `sleep 30` or a writer that never goes quiet.

`process::tests::streamed_run_returns_when_a_descendant_holds_the_pipe`:

```
did not return within 3s
FAILED
```

`process::tests::streamed_run_returns_when_a_descendant_keeps_writing`:

```
did not return within 3s
FAILED
```

`process::tests::quiet_run_returns_when_a_descendant_holds_the_pipe`:

```
did not return within 3s
FAILED
```

`process::tests::quiet_run_timeout_kills_what_the_child_started`:

```
the grandchild 58687 survived the timeout
FAILED
```

`cli_process::tests::a_run_returns_when_a_descendant_holds_the_pipe`:

```
did not return within 3s
FAILED
```

`cli_process::tests::a_run_returns_when_a_descendant_keeps_writing`:

```
did not return within 3s
FAILED
```

`cli_process::tests::a_stream_returns_when_a_descendant_holds_the_pipe`:

```
did not return within 3s
FAILED
```

## After fix

| Command                                                                        | Result                    |
| ------------------------------------------------------------------------------ | ------------------------- |
| `cargo test -p ide-tools --lib descendant`                                     | 3 passed (~1s drain each) |
| `cargo test -p ide-tools --lib quiet_run_timeout_kills_what_the_child_started` | ok (0.23s)                |
| `cargo test -p ide-core --lib cli_process::tests`                              | 3 passed (3.17s)          |
| `cargo test -p ide-core`                                                       | 240 passed                |
| `cargo test -p ide-tools`                                                      | 226 passed, 1 ignored     |
| `cargo fmt --all`                                                              | ok                        |
| `cargo clippy -p ide-core -p ide-tools --all-targets -- -D warnings`           | ok                        |

## Scope

Items 2, 3, 4, 5, 6, 7, 8 not touched. No `ide-run` / `ide-terminal` / `InstallSlot` / download-cache / npm-prefix / coverage-probe changes. Main workspace product code not edited.

Not pushed. Not opened as PR. Log not committed.
