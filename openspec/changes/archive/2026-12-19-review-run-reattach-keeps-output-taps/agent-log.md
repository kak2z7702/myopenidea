# Agent log: review-run-reattach-keeps-output-taps

Worktree: `/Users/alex/GolandProjects/myopenidea/.worktrees/rv-run-reattach`
Branch: `fix/review-run-reattach-taps` from `upstream/main` (`a08029dae`)

## Confirmation

On the new worktree, `ProcessManager::reattach` still replaces `on_output` and the entry sink (`crates/ide-run/src/process.rs`). `detach_output` still sets `on_output` to a no-op. Start-time taps (`tee_output`, host wrappers) are not kept. Continuing with the decided fix.

## Before the fix

```
cargo test -p ide-run --test integration -- reattach_keeps_saving_console_output_to_file detach_output_keeps_saving_console_output_to_file reattach_keeps_the_start_time_sink_wrapper -- --nocapture
```

```
running 3 tests
test process::reattach_keeps_the_start_time_sink_wrapper ... FAILED
test process::detach_output_keeps_saving_console_output_to_file ... FAILED
test process::reattach_keeps_saving_console_output_to_file ... FAILED

---- process::reattach_keeps_the_start_time_sink_wrapper stdout ----
start-time sink wrapper missed RunExited

---- process::detach_output_keeps_saving_console_output_to_file stdout ----
/bin/sh -c 'printf '\''first\n'\''; sleep 1; printf '\''second\n'\'''
first

---- process::reattach_keeps_saving_console_output_to_file stdout ----
/bin/sh -c 'printf '\''first\n'\''; sleep 1; printf '\''second\n'\'''
first

test result: FAILED. 0 passed; 3 failed; 0 ignored; 0 measured; 200 filtered out; finished in 1.03s
```

The first sink test passed the wrapped sink to `ProcessManager::start`. After the fix, `start` still treats that argument as the replaceable client, so the test was rewritten to use `start_tapped` with the wrapper on the permanent chain.

## After the fix

```
cargo test -p ide-run --test integration -- reattach_keeps_saving_console_output_to_file detach_output_keeps_saving_console_output_to_file reattach_keeps_the_start_time_sink_wrapper -- --nocapture
```

```
running 3 tests
test process::reattach_keeps_the_start_time_sink_wrapper ... ok
test process::detach_output_keeps_saving_console_output_to_file ... ok
test process::reattach_keeps_saving_console_output_to_file ... ok

test result: ok. 3 passed; 0 failed; 0 ignored; 0 measured; 200 filtered out; finished in 1.03s
```

`cargo test -p ide-run`:

- lib: `java_cmdline::tests::pathing_jar_runs_with_a_local_jdk` failed with `javac failed`. `/usr/bin/javac` exists, but `javac -version` reports `Unable to locate a Java Runtime`. Recorded as missing JDK, not caused by this change.
- lib with that test skipped: 231 passed.
- integration: 197 passed; 0 failed; 6 ignored.

`cargo test -p ide-host`:

- lib: 1201 passed.
- plugin/bin tests passed.
- integration: 645 passed; 1 failed; 80 ignored. Failure: `mcp_secrets::a_projects_own_values_stay_in_its_file` (secret leaked into a history blob). Unrelated to run output taps. Re-run of that test alone passed.

`cargo fmt --all`: ok.
`cargo clippy -p ide-run --all-targets -- -D warnings`: ok.
`cargo clippy -p ide-host --all-targets -- -D warnings`: ok after introducing `CaptureFn`.

## Commit

`986319c6619a01f2c00683f50c3118a6bb17bf65` on `fix/review-run-reattach-taps`. Not pushed. No PR.

## Files changed

- `crates/ide-run/src/process.rs`
- `crates/ide-run/src/lib.rs`
- `crates/ide-run/tests/integration/process.rs`
- `crates/ide-host/src/ops/run.rs`
- `crates/ide-host/src/mcp/run/configs.rs`

`agent.rs` was not changed: agent output and sink wrappers stay on the permanent chain.
