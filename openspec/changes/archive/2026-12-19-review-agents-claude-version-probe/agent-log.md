# Agent log — review-agents-claude-version-probe

Worktree: `.worktrees/rv-claude-version`
Branch: `fix/review-claude-version-probe`

## Confirmed before apply

- `Shim::version` called `.output()` with no timeout (`claude/mod.rs`).
- `version_of` used `try_wait` with deadline, then `wait_with_output()` with no deadline (`native/mod.rs`).
- New `Shim` per `connect` / `connect_remote` — per-shim cache would not help across connects.

## Test — before fix

```
cargo test -p ide-agent native::claude::tests::a_hanging_version_probe_does_not_delay_initialize -- --exact
```

```
test native::claude::tests::a_hanging_version_probe_does_not_delay_initialize has been running for over 60 seconds
test native::claude::tests::a_hanging_version_probe_does_not_delay_initialize ... FAILED

thread '...' panicked at crates/ide-agent/src/native/claude/tests.rs:1455:6:
initialize must answer within six seconds: Elapsed(())

test result: FAILED. 0 passed; 1 failed; finished in 60.23s
```

## Test — after fix

```
cargo test -p ide-agent version_probe --
```

```
test native::claude::tests::a_hanging_version_probe_does_not_delay_initialize ... ok
test native::claude::tests::version_probe_is_cached_across_connections ... ok
test native::claude::tests::remote_version_probe_does_not_reuse_the_local_cache ... ok
test native::tests::newest_install_ignores_a_version_probe_that_times_out ... ok

test result: ok. 4 passed; finished in 10.03s
```

## Full suite

```
cargo test -p ide-agent
```

Exit 0 (855 tests; 2 ignored).

## fmt / clippy

- `cargo fmt --all` — exit 0
- `cargo clippy -p ide-agent --all-targets -- -D warnings` — exit 0

## Not changed

- `crates/ide-core/src/cli_process.rs` — no diff vs `upstream/main`

## Review follow-up (Grok)

Worktree: `.worktrees/rv-claude-version`
Branch: `fix/review-claude-version-probe`
Previous commit: `a43e6459d`
New commit: `8e0b2fa74` (`fix(agent): kill a hung Claude version probe itself`)

Findings addressed:

- Timeout kept the `Child` on the caller thread and called `kill_tree` (tree + child + reap) before wait, so a lone `--version` is killed while the pid is still owned.
- Hang tests record the probe pid (`exec sleep`) and assert `process_alive` is false after the timeout. Cache tests unchanged.

### Version tests

```
cargo test -p ide-agent version_probe --
```

```
test native::tests::newest_install_ignores_a_version_probe_that_times_out ... ok
test native::claude::tests::a_hanging_version_probe_does_not_delay_initialize ... ok
test native::claude::tests::version_probe_is_cached_across_connections ... ok
test native::claude::tests::remote_version_probe_does_not_reuse_the_local_cache ... ok

test result: ok. 4 passed; 0 failed; 0 ignored; 0 measured; 851 filtered out; finished in 10.02s
```

### Full suite

```
cargo test -p ide-agent
```

```
test result: ok. 849 passed; 0 failed; 6 ignored; 0 measured; 0 filtered out; finished in 83.67s
```

Doc-tests: 0.

### fmt / clippy

- `cargo fmt --all` — exit 0
- `cargo clippy -p ide-agent --all-targets -- -D warnings` — exit 0

Not pushed. No PR.
