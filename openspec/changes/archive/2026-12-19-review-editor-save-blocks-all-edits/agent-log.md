# Agent log — review-editor-save-blocks-all-edits

## Step 1 — worktree and bug check

- Created worktree `.worktrees/rv-save-blocks`, branch `fix/review-save-blocks-edits` from `upstream/main` @ `4bf760a84`.
- Branch and path were absent before create. Existing `.worktrees/*` left untouched.
- Main workspace product code not edited.

Bug still present on this snapshot:

- `Documents::save` calls `with_doc` (`crates/ide-workspace/src/documents.rs`).
- `with_doc` takes the project-wide `operations: ReentrantMutex<()>` for the whole callback.
- Inside that callback, `write` runs `save_buffer` / `ide_vfs::save_file` (disk write and fsync) and then `DocumentObserver::saved`.
- `Documents::edit` also goes through `with_doc`, so an edit of another document waits until the save releases `operations`.
- `HistoryObserver::saved` (`crates/ide-host/src/project.rs`) calls `LocalHistory::record_saved`, which may fsync a new blob; an existing blob is reused and is not always fsynced again.
- `HistoryObserver::changed` calls `record_original`, which reads the source file from disk.

A freeze of the whole window was not confirmed and is not claimed.

Merged work kept: `review-core-close-window-edit-lock` (`clear_workspace_edit_history` off the close path) and the document lock-order fix (`has_unsaved_changes` drops the registry before locking slots; `save_as` still takes the slot then the registry).

## Step 2 — pre-fix test

```bash
cd .worktrees/rv-save-blocks
cargo test -p ide-workspace --test integration documents::edit_completes_while_another_document_save_is_blocked_on_io -- --exact --nocapture
```

```
thread 'documents::edit_completes_while_another_document_save_is_blocked_on_io' panicked at crates/ide-workspace/tests/integration/documents.rs:2758:26:
edit of another document waited for a save blocked on IO: Timeout
test documents::edit_completes_while_another_document_save_is_blocked_on_io ... FAILED
test result: FAILED. 0 passed; 1 failed; 0 ignored; 0 measured; 144 filtered out; finished in 2.06s
```

The test stalls the next save in `Documents::write` with `test_block_save_io`, then requires the other document's `edit` to finish within 2s. Before the fix it timed out. Cargo did not hang.

## Step 3 — fix

- `operations` is a re-entrant shared/exclusive lock: ordinary document ops take it shared; workspace transactions, rollback/undo/redo, close, save_as, copy_as and release_client_refs take it exclusive.
- `with_doc` takes the shared lock, so a save of B no longer blocks an edit of A. The document slot still serializes one document.
- `open` reads and decodes before the lock, then rechecks that the path is still closed and that the disk stamp matches.
- `reload_from_disk` loads outside the lock, then rechecks path identity, document version and the loaded stamp.
- `HistoryObserver` captures original bytes on the first change, queues history writes, and flushes after the document lock is released. `record_original_captured` stores those captured bytes. Save still waits for the history write, so order and durability stay the same. An existing blob is still reused and is not always fsynced again.

## Step 4 — post-fix test

```
test documents::edit_completes_while_another_document_save_is_blocked_on_io ... ok
test result: ok. 1 passed; 0 failed; 0 ignored; 0 measured; 144 filtered out; finished in 0.02s
```

After rustfmt, the same test passed again in 0.05s.

## Step 5 — crate checks

`cargo test -p ide-workspace`:

- lib: 352 passed, 1 failed — `history::tests::a_500_file_watcher_batch_costs_the_writes_not_an_fsync_per_blob`. Timing assertion: watcher batch was cheaper than durable (for example 2274 ms vs 4308 ms) but not by the required 2x. Unrelated to this change (`record_external` / `record_file` untouched). Retried twice, same failure.
- `history::tests::captured_original_survives_an_overwrite_before_it_is_stored`: ok
- integration: 145 passed

`cargo test -p ide-host`: lib 1204 passed, 6 ignored; integration 647 passed, 80 ignored; remaining test binaries ok.

`cargo fmt --all`: ok

`cargo clippy -p ide-workspace --all-targets -- -D warnings`: ok

`cargo clippy -p ide-host --all-targets -- -D warnings`: ok

Target directory is this worktree's `target/`. Not pushed. No PR.

## Commit

`5294fdf086c4abca10adf4b5cbfef8b44651172a` — `fix(editor): don't hold the documents lock across save IO`

Files: `crates/ide-workspace/src/documents.rs`, `crates/ide-workspace/src/documents/workspace_edit.rs`, `crates/ide-workspace/src/history.rs`, `crates/ide-workspace/src/lib.rs`, `crates/ide-workspace/tests/integration/documents.rs`, `crates/ide-host/src/project.rs`. Log not committed.
