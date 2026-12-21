# Agent log: review-editor-watcher-self-join

Worktree: `/Users/alex/GolandProjects/myopenidea/.worktrees/rv-watcher-join`
Branch: `fix/review-watcher-self-join`

## Bug still present?

Yes, on this tree before the fix. `Drop for Inner` in `crates/ide-vfs/src/watch.rs` always `join()`ed the debounce thread. The project `on_change` callback in `crates/ide-host/src/project.rs` still upgrades `Weak<Watcher>` to `Arc<Watcher>` (`watcher_weak.get().and_then(Weak::upgrade)`).

The new unit test reproduced the Unix failure on the unfixed code: the debounce thread panicked with `failed to join thread: Resource deadlock avoided (os error 11)`.

## Fix

Minimal first stage only: skip `join()` in `Drop for Inner` when `std::thread::current().id() == handle.thread().id()`. The existing stop/wake/drop-watcher sequence is unchanged. Dropping from another thread still joins and waits. No non-owning handle; `ide-host` was not changed.

## Files changed

- `crates/ide-vfs/src/watch.rs`

## Tests

Before the fix:

```
cargo test -p ide-vfs --lib dropping_the_last_watcher_on_the_callback_thread_does_not_join_itself -- --nocapture
```

Failed. Watch thread: `failed to join thread: Resource deadlock avoided (os error 11)`. Test assertion: `dropping Watcher on its own thread must not panic`.

After the fix:

```
cargo test -p ide-vfs --lib dropping_the_last_watcher_on_the_callback_thread_does_not_join_itself -- --nocapture
```

Passed: 1 passed.

```
cargo test -p ide-vfs
```

Passed: lib 104 passed, 1 ignored; `tests/save_in_place.rs` 5 passed; `tests/vfs.rs` 29 passed; doc-tests 0.

`ide-host` was not touched, so `cargo test -p ide-host` was not run.

## Commit

`91c54a3785db818dceefb2e71b44605ccd5d074f`

## Remaining risk

The callback can still drop the last `Arc<Watcher>` on the debounce thread. That path no longer panics or hangs, but `drop` of the owner on another thread can return while the callback still holds the last strong ref, so the public “no callback after drop returns” guarantee is not kept on this self-drop path. Windows hang was not re-run here. A non-owning handle remains a possible second stage.
