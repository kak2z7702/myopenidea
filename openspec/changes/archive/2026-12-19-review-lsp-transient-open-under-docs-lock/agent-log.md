# review-lsp-transient-open-under-docs-lock

## Worktree

- Path: `.worktrees/rv-lsp-transient`
- Branch: `fix/review-lsp-transient-open` from `upstream/main` @ `08cd76e6a`
- Commit: `535e54c78` `fix(lsp): serialise transient didOpen outside the documents lock`
- Not pushed. No pull request.

## Bug confirmation on `upstream/main`

`LspManager::open_transient` (`crates/ide-lsp/src/scope.rs`) took `self.docs.lock()` and, for each candidate, built `json!` with the file text and called `peer.notify("textDocument/didOpen", …)` while holding that lock. `Peer::notify` `to_value`d and `to_vec`d before enqueueing.

`user_did_open` still takes transient ownership, sends `didClose`, then the user's `didOpen`. A delayed transient `didOpen` after releasing `docs` without a recheck could still land after the user's open.

`release_transient` decremented `holders` before comparing generations. `hold_transient` replaced the entry when `t.generation != generation`, including a late older generation.

Stale-generation notification handling and the long stdout skip were present and were left in place.

The stop condition was not met: a stale transient open could still close or reopen a user document if `didOpen` were sent after releasing `docs` without rechecking open state and generation.

## Before

`cargo test -p ide-lsp --lib a_release_from_a_retired_generation -- --nocapture`:

```
test server::tests::a_release_from_a_retired_generation_does_not_drop_the_current_hold ... FAILED
thread 'server::tests::a_release_from_a_retired_generation_does_not_drop_the_current_hold' panicked at crates/ide-lsp/src/server.rs:1876:9:
the current generation still holds the file
```

`cargo test -p ide-lsp --lib a_hold_from_a_retired_generation -- --nocapture`:

```
test server::tests::a_hold_from_a_retired_generation_does_not_replace_the_current_hold ... FAILED
thread 'server::tests::a_hold_from_a_retired_generation_does_not_replace_the_current_hold' panicked at crates/ide-lsp/src/server.rs:1887:9:
an older generation must not take the file over
```

`cargo test -p ide-lsp --test integration a_references_search_does_not_hold_docs_while_serialising_did_open -- --nocapture`:

```
thread 'mock_server::a_references_search_does_not_hold_docs_while_serialising_did_open' panicked at crates/ide-lsp/tests/integration/mock_server.rs:8584:5:
did_change waited 6.749196292s while candidate files were opened
```

## Change

`open_transient` serialises `didOpen` bodies in 4 MiB batches outside `docs`. Under `docs` it rechecks open state and generation, registers the hold, and enqueues the prepared bytes without waiting for JSON-RPC queue space. `hold_locked` / `hold_alone` prepare the same way. Razor holds and cancellation stay on the same path.

`release_transient` returns false without touching the entry when the generation differs. `hold_transient` ignores a late older generation while a newer instance still holds the file.

`Peer::prepare_notify` / `Peer::send_prepared` serialise outside the lock and enqueue without waiting.

lsp-minor items 1, 3, and 4 were not implemented.

## After

| Command                                                                                                      | Result                                                          |
| ------------------------------------------------------------------------------------------------------------ | --------------------------------------------------------------- |
| `cargo test -p ide-lsp --lib a_release_from_a_retired_generation`                                            | passed                                                          |
| `cargo test -p ide-lsp --lib a_hold_from_a_retired_generation`                                               | passed                                                          |
| `cargo test -p ide-lsp --test integration a_references_search_does_not_hold_docs_while_serialising_did_open` | passed (`did_change` stayed under 500 ms)                       |
| `cargo test -p ide-lsp`                                                                                      | lib: 353 passed, 2 ignored; integration: 356 passed, 40 ignored |
| `cargo fmt --all`                                                                                            | ok                                                              |
| `cargo clippy -p ide-lsp -p ide-jsonrpc --all-targets -- -D warnings`                                        | ok                                                              |

## Files changed

- `crates/ide-jsonrpc/src/lib.rs`
- `crates/ide-lsp/src/scope.rs`
- `crates/ide-lsp/src/server.rs`
- `crates/ide-lsp/tests/integration/mock_server.rs`

The main workspace product tree was not edited. The log was not committed.
