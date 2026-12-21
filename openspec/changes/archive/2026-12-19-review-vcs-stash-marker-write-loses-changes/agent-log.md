# Agent log: review-vcs-stash-marker-write-loses-changes

## Scope

- Worktree: `/Users/alex/GolandProjects/myopenidea/.worktrees/rv-vcs-stash`
- Branch: `fix/review-vcs-stash-marker`
- Base: `upstream/main` @ `4f615490b`
- Commit: `07fa4908cbdc797706aa8586e7aadca32de32564`
- Files changed: `crates/ide-vcs/src/preserve.rs`

## Bug confirmation

On this tree, `save_locked` still returned immediately after a successful `git stash push` when either:

- `remove_if_exists(&deleted_list)?` failed (empty deletions list), or
- `write_marker(r, &saved)?` failed

Neighbouring failures already used `rolled_back(..., restore_entry(...))`. These two paths did not, so the working tree stayed clean, the only copy of the local changes remained in the stash, and the IDE had no marker to offer restore.

## Fix

Both failure paths now restore the stash the same way as the neighbouring steps:

```rust
if let Err(error) = remove_saved_deletions(&deleted_list) {
    return Err(rolled_back(error, restore_entry(r, Saved::Stash(stash), false)));
}
...
if let Err(error) = write_marker(r, &saved) {
    return Err(rolled_back(error, restore_entry(r, saved, false)));
}
```

`remove_saved_deletions` is a thin wrapper around `remove_if_exists` so tests can inject a failure after the stash without changing restore cleanup.

## Regression tests

Added in `preserve.rs`:

- `failed_marker_write_after_stash_restores_local_changes`
- `failed_deleted_list_removal_after_stash_restores_local_changes`

Each test creates a repo with a local edit, injects the post-stash failure, and asserts:

- `save` returns the injected error
- `file.txt` is `changed\n` again
- the stash list is empty
- `.git/openidea-saved-changes` is absent

### Before the fix

```
cargo test -p ide-vcs --lib preserve::tests -- --nocapture
```

```
test preserve::tests::failed_marker_write_after_stash_restores_local_changes ... FAILED
assertion `left == right` failed
  left: "base\n"
 right: "changed\n"

test preserve::tests::failed_deleted_list_removal_after_stash_restores_local_changes ... FAILED
assertion `left == right` failed
  left: "base\n"
 right: "changed\n"

test result: FAILED. 0 passed; 2 failed
```

### After the fix

```
cargo test -p ide-vcs --lib preserve::tests -- --nocapture
```

```
test preserve::tests::failed_deleted_list_removal_after_stash_restores_local_changes ... ok
test preserve::tests::failed_marker_write_after_stash_restores_local_changes ... ok

test result: ok. 2 passed; 0 failed
```

## `cargo test -p ide-vcs`

Used this worktree's own `target/`.

- lib: 159 passed
- `blame_home_paths`: 1 passed
- remaining crate tests (`lfs_image`, `lfs_pull`, `many_repositories`, `patch_user_config`, `submodule_init`): all passed
- `integration`: 433 passed, 3 ignored, 2 failed

The two integration failures are pre-existing timing checks, unrelated to this change, and they also fail on the unmodified base:

- `log_shape::no_merges_on_concurrent_pull_requests_loads_its_first_page_quickly` (`took 13.3s`, budget 5s)
- `log_shape::no_merges_with_hundreds_of_open_pull_requests_links_only_the_newest` (`took 13.8s`, budget 5s)

On the unmodified tree they took about 9.7s each and still exceeded the 5s budget.

## Other

- `cargo fmt -p ide-vcs` on the changed crate
- Not pushed; no PR opened
