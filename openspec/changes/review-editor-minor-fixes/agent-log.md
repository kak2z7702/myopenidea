# 02-4

## Worktree

- Path: `.worktrees/rv-doc-lock-order`
- Branch: `fix/review-doc-lock-order` from `upstream/main` @ `c79491561`
- Commit: `dd846520d` (not pushed)
- Product change: `crates/ide-workspace/src/documents.rs` only
- Not committed: this log

## Finding

Opposite lock order still present on `upstream/main`.

- `save_as` takes `operations`, then `with_doc` locks the document slot, then `self.registry.lock()` to re-key (`documents.rs` around the post-write registry lock).
- `has_unsaved_changes` locked the registry and, while holding it, locked each slot (`self.registry.lock().docs.values().any(|entry| entry.slot.lock().dirty)`).

`has_unsaved_changes` did not already collect slot handles and drop the registry. `sync_open_documents` and `untitled_buffers` already did.

## Change

`has_unsaved_changes` clones the slot handles under the registry lock, drops that lock, then reads `dirty`. No `try_lock`. A slot that is busy is waited on, so it is not reported clean. `save_as` lock order unchanged. `workspace_edit.rs` not edited. Items 02-6, 02-7, 02-8, 02-9 and `review-editor-search-registry-lock` not started.

## Test

`documents::tests::has_unsaved_changes_locks_slots_after_releasing_the_registry` in the same module (private `registry` / slot; no public test-only API).

One thread holds the slot and then locks the registry (`save_as`'s order). The other calls `has_unsaved_changes`. The registry lock uses `try_lock_for(500ms)` so the old order fails the assertion instead of hanging the process. The checker must not return while the slot is still held, and a dirty document still reports unsaved.

### Before (old order)

```
thread 'documents::tests::has_unsaved_changes_locks_slots_after_releasing_the_registry' panicked at crates/ide-workspace/src/documents.rs:2133:9:
has_unsaved_changes held the registry while waiting for a document slot
test documents::tests::has_unsaved_changes_locks_slots_after_releasing_the_registry ... FAILED
test result: FAILED. 0 passed; 1 failed; 0 ignored; 0 measured; 346 filtered out; finished in 0.52s
```

### After

| Command                                                                                                                       | Result                                                                                        |
| ----------------------------------------------------------------------------------------------------------------------------- | --------------------------------------------------------------------------------------------- |
| `cargo test -p ide-workspace documents`                                                                                       | lib 24 passed (includes the new test); integration `documents` 100 passed                     |
| `cargo test -p ide-workspace`                                                                                                 | lib 347 passed; integration 144 passed; doctests 0                                            |
| `cargo test -p ide-workspace --lib documents::tests::has_unsaved_changes_locks_slots_after_releasing_the_registry -- --exact` | 1 passed in 0.21s (after the clippy assertion tweak)                                          |
| `cargo fmt --all`                                                                                                             | ok                                                                                            |
| `cargo clippy -p ide-workspace --all-targets -- -D warnings`                                                                  | ok (first run failed on `bool_assert_comparison`; fixed `assert_eq!(..., true)` to `assert!`) |

Target directory is this worktree's `target/`.
