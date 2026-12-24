# Item 3: subagent task persist

## Worktree

- Path: `.worktrees/rv-agent-persist`
- Branch: `fix/review-agent-subagent-persist`
- Base: `upstream/main` @ `e3000ccf7`

## Bug confirmed

Yes. On `e3000ccf7`, every `subagent_update` called `persist_soon_for_epoch`. Saves were already coalesced to `SAVE_DELAY` (250 ms), but each coalesced save still ran `save_locked`: clone the whole task under `state.lock()` via `task_file()`, then rewrite `<id>.json`.

### Before fix (`cargo test -p ide-agent --lib subagent_updates_do_not_clone_or_rewrite_the_full_task`)

```
thread 'tests::subagent_updates_do_not_clone_or_rewrite_the_full_task' panicked at crates/ide-agent/src/tests.rs:2494:5:
assertion `left == right` failed: subagent ticks rewrote the whole task file
  left: 3
 right: 2
test tests::subagent_updates_do_not_clone_or_rewrite_the_full_task ... FAILED
```

## Fix

Keep `SAVE_DELAY` coalescing. A save asked for only by `subagent_update` now copies subagent conversations and cards, and writes `<id>.subagents` beside the task file. It does not clone the main transcript or rewrite `<id>.json`. The next full save (`persist`, turn stop, shutdown, other `persist_soon` callers) writes the latest subagent state into the task file and removes the sidecar. Load overlays a leftover sidecar onto the task file, so a crash still keeps subagent progress. `user_question` still schedules a full save. Task file format is unchanged. Previous stores without a sidecar load as before.

## Files changed

- `crates/ide-agent/src/lib.rs`
- `crates/ide-agent/src/tests.rs`
- `crates/ide-agent/src/conversation.rs`
- `crates/ide-agent/src/timeline.rs`

## Test command and result

```
cargo test -p ide-agent
```

```
test result: ok. 880 passed; 0 failed; 6 ignored; 0 measured; 0 filtered out
Doc-tests ide_agent: 0 tests
```

`CARGO_TARGET_DIR` was this worktree's `target/`.

## Commit hash

`067bf094ad8a430daef70809db08ebfbe97cb503`

## Scope

Only item 3. Items 1, 2, and 4 were not changed. `crates/ide-agent/src/native/claude/` was not touched.
