# Agent log: review-vcs-git-mutations-no-cancel (stage 1)

## Worktree

- Path: `.worktrees/rv-git-cancel`
- Branch: `fix/review-git-mutations-cancel` from `upstream/main` @ `4bf760a84`
- Main workspace product code not edited. Log not committed. Not pushed. No PR.

## Confirm on worktree

- `run_raw_env_once` spawned git and blocked in `child.wait_with_output()`.
- No `own_group`, no `terminate_tree`, no timeout, no output cap on that path.
- `own_group` / `terminate_tree` already existed on `run_capture` / `run_streaming`, which mutating `run` / `run_raw` / `run_env` / `run_paths` did not use.
- Bug confirmed. Stage 1 implemented: `own_group` / `terminate_tree` + timeout.
- Token plumbing through `write.rs` and `ide-host` left for stage 2.
- Output cap left open (proposal question; Решение names timeout and process-tree kill first). Capture uses `usize::MAX`.

## Implementation

- `run_raw_env_once` now captures through `capture_with_stdout`, which already calls `own_group` and `terminate_tree`.
- Default safety timeout: 600s. Tests override it per thread.
- On timeout the process tree is terminated and the call returns `TimedOut` (`git did not finish in time`).
- `index.lock` retry loop unchanged.

## Test

`cli::mutation_timeout_tests::a_hung_commit_is_stopped_and_does_not_leave_the_child_running`

- Trusted repo, `pre-commit` hook writes its pid, starts `sleep 120`, waits.
- `run(..., commit)` on a worker thread. Test waits at most 8s so cargo cannot hang.
- After the bound, leftover hook/sleep pids from this test are SIGKILLed.

### Before fix

```
thread 'cli::mutation_timeout_tests::a_hung_commit_is_stopped_and_does_not_leave_the_child_running' panicked at crates/ide-vcs/src/cli.rs:1824:49:
hung commit still running after 8.27419325s
test cli::mutation_timeout_tests::a_hung_commit_is_stopped_and_does_not_leave_the_child_running ... FAILED
test result: FAILED. 0 passed; 1 failed; 0 ignored; 0 measured; 154 filtered out; finished in 8.41s
```

### After fix

```
test cli::mutation_timeout_tests::a_hung_commit_is_stopped_and_does_not_leave_the_child_running ... ok
test result: ok. 1 passed; 0 failed; ... finished in 2.14s
```

Also passed inside `cargo test -p ide-vcs` lib suite (155 passed).

## Checks

- `cargo test -p ide-vcs`: lib 155 passed (hang test ok). Integration: 433 passed, 3 ignored, 2 failed:
  - `log_shape::no_merges_on_concurrent_pull_requests_loads_its_first_page_quickly` (5s budget)
  - `log_shape::no_merges_with_hundreds_of_open_pull_requests_links_only_the_newest` (5s budget)
- Same two integration tests also failed on the unfixed tree under the same machine load (`took 10.47s` / `11.65s`). Isolated `log_shape::no_merges` with the fix: 4 passed in 4.63s.
- `cargo fmt --all`: ok
- `cargo clippy -p ide-vcs --all-targets -- -D warnings`: ok

## Commit

- `cf0926576a739d494ee23e384bd5fe9154dc8971` `fix(vcs): stop a hung mutating git command`
- Not pushed. No PR.

## Left for stage 2

- Thread cancellation tokens through mutating commands in `write.rs` and `ide-host`.
- Output cap, if maintainers decide it belongs on this path.
