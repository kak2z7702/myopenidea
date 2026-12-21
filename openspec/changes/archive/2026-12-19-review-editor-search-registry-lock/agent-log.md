# Agent log — review-editor-search-registry-lock

## Step 1 — worktree

- Fetched `upstream/main`.
- Created worktree `.worktrees/rv-search-registry` on branch `fix/review-search-registry-lock` from `upstream/main` (`e4e498b46`).
- Branch and worktree did not already exist.

## Step 2 — bug check on the new worktree

Bug **still present**. `Documents::lookup` (`crates/ide-workspace/src/documents.rs:672-679` on `upstream/main`) called `dunce::canonicalize(path)` while the caller held `self.registry.lock()`:

- `by_path`: `Self::lookup(&self.registry.lock(), path)` — the guard lived for the whole `lookup`.
- Find in Files overlay: `search_text_of` → `text_of` → `by_path`, then on a miss `native_to_ascii_for` → `by_path` again.
- Watcher: `reload_from_disk` → `by_path`.

`has_unsaved_changes` already drops the registry before locking slots. Not redone.

Canonicalize did **not** already run without the registry lock on the `by_path` path. Continued with the decided fix.

## Decision followed

From proposal **Решение**: move canonicalization out of `by_path`; on a miss drop the registry, canonicalize, re-lock, recheck the original and canonical keys; skip the second lookup for a closed file in `search_text_of`; keep atomic checks in `open`, `save_as`, `copy_as`. No whole-search key snapshot. No `save_as` lock-order change. `ide-host` callers unchanged.

## Step 3 — tests and fix

Worked only in `.worktrees/rv-search-registry`. Own `target/`.

### Test added (before the production `by_path` change)

Visibility: unit tests in `documents.rs` can lock `Documents.registry`. A `cfg(test)` hook runs immediately before `dunce::canonicalize`. The test `by_path_releases_registry_before_canonicalize` pauses in that hook and requires another thread to `try_lock_for` the registry. That is a lock-held check, not a timing assertion about search speed.

Also added `by_path_finds_open_documents_including_canonicalized_paths` (exact path, closed path, symlink that needs canonicalize, open-document `text_of` / `search_text_of`).

### Pre-fix

```bash
cd /Users/alex/GolandProjects/myopenidea/.worktrees/rv-search-registry
cargo test -p ide-workspace --lib by_path_releases_registry_before_canonicalize -- --nocapture
```

```
thread 'documents::tests::by_path_releases_registry_before_canonicalize' panicked at crates/ide-workspace/src/documents.rs:2238:9:
by_path held the document registry across canonicalize
test documents::tests::by_path_releases_registry_before_canonicalize ... FAILED
test result: FAILED. 0 passed; 1 failed; 0 ignored; 0 measured; 348 filtered out; finished in 0.51s
```

### Fix

- `by_path` looks up the given path under the registry; on a miss with open documents it drops the lock, canonicalizes, re-locks, and rechecks the original path and the canonical key.
- `search_text_of` looks up once; a closed file uses `FileDefaults::native_to_ascii_for` and does not call `by_path` again.
- `lookup` stays the atomic helper for `open` / `reopen` / `save_as` / `copy_as`.

### Post-fix

```bash
cargo test -p ide-workspace --lib by_path_ -- --nocapture
```

```
test documents::tests::by_path_finds_open_documents_including_canonicalized_paths ... ok
test documents::tests::by_path_releases_registry_before_canonicalize ... ok
test result: ok. 2 passed; 0 failed; 0 ignored; 0 measured; 347 filtered out; finished in 0.02s
```

```bash
cargo test -p ide-workspace
```

```
lib: 349 passed; 0 failed
integration: 144 passed; 0 failed
doc-tests: 0 passed
```

```bash
cargo fmt --all
```

ok

```bash
cargo clippy -p ide-workspace --all-targets -- -D warnings
```

ok (after naming the test hook type to satisfy `clippy::type_complexity`)

Re-ran `cargo test -p ide-workspace` after the clippy fix: same pass counts.

No 100,000-file measurement. No whole-search key snapshot.

## Commit

- `aeda3965ff6113f92d406ca323aafdb00e2b8ba9` — `fix(editor): canonicalize search paths without holding the document registry`
- Files: `crates/ide-workspace/src/documents.rs`
- Not pushed. No PR.
- This log is not committed.
