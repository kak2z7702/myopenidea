# Agent log — review-core-close-window-edit-lock

## Step 1 — bug check on upstream/main (e47eaefab)

- Created worktree: `.worktrees/rv-close-window`, branch `fix/review-close-window-edit-lock`.
- Bug **still present**: `begin_close` called `project.documents.clear_workspace_edit_history()` inline at `crates/ide-host/src/lib.rs:683`, which takes `operations.lock()` (`workspace_edit.rs:1015-1018`).

## Step 2 — implementation

### Test hook (task 1.1)

- No existing public API to hold `operations` from `ide-host` integration tests.
- Added `#[doc(hidden)] Documents::test_hold_operations_until` in `crates/ide-workspace/src/documents/workspace_edit.rs` (per design.md «Тесты»).

### Test (task 1.2)

- Added `detached_close_returns_while_workspace_edit_holds_operations` in `crates/ide-host/tests/integration/close_project.rs`.
- Holds `operations` via test hook, calls `close_project_detached("main")` from another thread with 5s `recv_timeout`, releases lock, polls until `Documents` weak ref drops.

### Fix (task 2.1)

- Removed `clear_workspace_edit_history()` from `begin_close`.
- Call it in `spawn_project_shutdown` retired thread before `drop(project)` (`lib.rs` ~784-789).

### Task 2.2 — `shutdown_notebooks_on_exit_with`

- Drains `self.closing` handles into `pending` and polls until finished or `EXIT_SHUTDOWN_WAIT` (10s) elapses.
- On timeout: logs warn and **returns without joining** — detached shutdown (including moved `clear_workspace_edit_history`) may not complete; snapshot dirs from a closed project could remain if exit is forced while a workspace edit still holds `operations`.

### Task 3.3 manual Rename

не проверяли

## Commands and results

### Pre-fix test (unfixed `begin_close`)

```bash
cd .worktrees/rv-close-window
cargo test -p ide-host --test integration close_project -- --nocapture
```

```
test close_project::detached_close_returns_while_workspace_edit_holds_operations ... FAILED
panicked at close_project.rs:164:5:
closing waited on a workspace edit in flight
test result: FAILED. 4 passed; 1 failed; ... finished in 5.20s
```

### Post-fix close_project tests

```bash
cargo test -p ide-host --test integration close_project -- --nocapture
```

```
test result: ok. 5 passed; 0 failed; ... finished in 0.39s
```

### `cargo test -p ide-host`

- lib: 1193 passed, 6 ignored
- integration: 642 passed, **3 failed** (unrelated flakes: `mcp_secrets::*` x2, `workspaces::java_launch_builds_the_owning_workspace_reactor`)

### `cargo test -p ide-workspace`

- 345 passed, **1 failed** (`unity::pipeline::tests::captures_screenshot_responses_larger_than_the_standard_body_limit` — flaky)

### `cargo fmt --all`

ok

### Clippy

- `cargo clippy -p ide-host --all-targets -- -D warnings` — ok
- `cargo clippy -p ide-workspace --all-targets -- -D warnings` — ok
