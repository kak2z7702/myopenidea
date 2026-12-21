# Agent log: review-agents-composer-shell-unbounded

## Setup

- Fetched `upstream/main`.
- Created worktree `.worktrees/rv-composer-shell` on branch `fix/review-composer-shell` from `upstream/main` (`08cd76e6a`).
- Did not touch existing worktrees. Did not edit product code in the main workspace.

## Bug confirmation (worktree, before code changes)

`crates/ide-agent/src/shell.rs` on the new worktree still has the reported defects:

- `shell::run` uses `kill_on_drop(true)` and `ide_core::process::prepare`, but not `own_group`.
- stdout/stderr are read with `read_to_end` into unbounded `Vec`s; `tail()` runs only afterwards.
- `child.wait()` runs only after both pipes reach EOF, so a background grandchild can hang the command.
- On cancel the `Child` is dropped, which kills only the shell.

Output and process lifetime are not already bounded, so the fix proceeds.

Decision followed: variant 1 — keep `&` background processes after a normal shell exit; kill the whole tree on Stop.

## Commands

### Before (tests only, production `run` unchanged)

Cold `cargo test -p ide-agent --lib` compile: ~34m 30s.

```
cargo test -p ide-agent --lib shell::tests::a_background_command_returns_when_the_shell_exits -- --nocapture
```

```
thread 'shell::tests::a_background_command_returns_when_the_shell_exits' panicked at crates/ide-agent/src/shell.rs:184:10:
hung waiting for a background child to close the pipes: Elapsed(())
test shell::tests::a_background_command_returns_when_the_shell_exits ... FAILED
test result: FAILED. 0 passed; 1 failed; 0 ignored; 0 measured; 887 filtered out; finished in 5.01s
```

```
cargo test -p ide-agent --lib shell::tests::stopping_kills_the_whole_tree -- --nocapture
```

```
thread 'shell::tests::stopping_kills_the_whole_tree' panicked at crates/ide-agent/src/shell.rs:221:9:
sleep pid 99890 still running after Stop
test shell::tests::stopping_kills_the_whole_tree ... FAILED
test result: FAILED. 0 passed; 1 failed; 0 ignored; 0 measured; 887 filtered out; finished in 2.34s
```

```
cargo test -p ide-agent --lib shell::tests::huge_output_keeps_only_the_tail -- --nocapture
```

```
test shell::tests::huge_output_keeps_only_the_tail ... ok
test result: ok. 1 passed; 0 failed; 0 ignored; 0 measured; 887 filtered out; finished in 1.03s
```

The huge-output assertion currently passes because `tail()` still trims after buffering the whole 200 MB. The hang and orphan tests fail, which is the before evidence.

### After

Implemented in `crates/ide-agent/src/shell.rs` only:

- `own_group` at spawn; `kill_tree_of` on Stop.
- Ring tail of each stream (`MAX_STREAM` plus UTF-8 slack), truncation marker, char-boundary skip.
- Wait for the shell in parallel with pipe reads; `OUTPUT_DRAIN` of 1s after a normal exit.
- `&` children are left running after a normal shell exit (variant 1).

```
cargo test -p ide-agent --lib shell::tests::a_background_command_returns_when_the_shell_exits -- --nocapture
```

```
test shell::tests::a_background_command_returns_when_the_shell_exits ... ok
test result: ok. 1 passed; 0 failed; 0 ignored; 0 measured; 888 filtered out; finished in 1.02s
```

```
cargo test -p ide-agent --lib shell::tests::stopping_kills_the_whole_tree -- --nocapture
```

```
test shell::tests::stopping_kills_the_whole_tree ... ok
test result: ok. 1 passed; 0 failed; 0 ignored; 0 measured; 888 filtered out; finished in 0.11s
```

```
cargo test -p ide-agent --lib shell::
```

```
running 7 tests
test shell::tests::long_output_keeps_its_tail ... ok
test shell::tests::a_split_utf8_tail_stays_on_a_char_boundary ... ok
test shell::tests::runs_in_the_folder_and_reports_output_and_exit_code ... ok
test shell::tests::stopping_kills_the_whole_tree ... ok
test shell::tests::a_stopped_command_is_killed ... ok
test shell::tests::huge_output_keeps_only_the_tail ... ok
test shell::tests::a_background_command_returns_when_the_shell_exits ... ok
test result: ok. 7 passed; 0 failed; 0 ignored; 0 measured; 882 filtered out; finished in 1.02s
```

```
cargo test -p ide-agent
```

```
test result: ok. 883 passed; 0 failed; 6 ignored; 0 measured; 0 filtered out; finished in 63.55s
Doc-tests ide_agent: ok. 0 passed
```

```
cargo fmt --all
```

exit 0

```
cargo clippy -p ide-agent --all-targets -- -D warnings
```

```
Finished `dev` profile [unoptimized + debuginfo] target(s) in 6m 39s
```

exit 0

### Commit

- Branch: `fix/review-composer-shell`
- Worktree: `.worktrees/rv-composer-shell`
- Commit: `0b2c08cf0` `fix(agent): bound composer ! command output and process lifetime`
- Files: `crates/ide-agent/src/shell.rs`
- Not pushed. No PR. Log not committed. Plugin pipe handling and `cli_process.rs` unchanged.
