# review-lsp-stale-generation-notifications

## Worktree

- Path: `.worktrees/rv-lsp-stale-gen`
- Branch: `fix/review-lsp-stale-generation` from `upstream/main` @ `05d5404e2`
- Commit: `9ffeb39dd` `fix(lsp): ignore notifications from a closed server generation`
- Not pushed. No pull request.

## Confirmation

On this worktree, `ClientHandler::on_notification` still dispatched `$/progress`, `textDocument/publishDiagnostics`, and `experimental/serverStatus` with no live-generation check. `queue_cleanup` runs once from `on_closed` / `end_stop`. The jsonrpc supervisor does not wait for the notification queue. Notifications other than logging were not already dropped, so the fix was implemented.

The handler is not locked as a whole. Data is prepared outside `state`. The generation check, state update, and event enqueue happen under `server.state`. Events are published after the lock is released. `Starting` still accepts progress. `experimental/serverStatus` uses the same live check. `window/logMessage` still logs from a retired generation; its side effects run only while that generation is live. The supervisor still does not wait for the notification queue. Lock order stays `docs`, then `server.state`.

## Before

`cargo test -p ide-lsp --test integration stale_generation_notifications_do_not_revive_busy_or_closed_file_diagnostics -- --nocapture`

```
running 1 test

thread 'mock_server::stale_generation_notifications_do_not_revive_busy_or_closed_file_diagnostics' panicked at crates/ide-lsp/tests/integration/mock_server.rs:14748:5:
assertion `left == right` failed: a delayed progress begin from the closed generation must not keep the restarted server Busy
  left: Busy
 right: Ready
test mock_server::stale_generation_notifications_do_not_revive_busy_or_closed_file_diagnostics ... FAILED

test result: FAILED. 0 passed; 1 failed; 0 ignored; 0 measured; 393 filtered out; finished in 0.68s
```

The test held the old generation's first notification, queued `$/progress` begin and `publishDiagnostics` for a closed file, restarted, then released the hold. It did not hang.

## After

| Command                                                                                                                                | Result                                                          |
| -------------------------------------------------------------------------------------------------------------------------------------- | --------------------------------------------------------------- |
| `cargo test -p ide-lsp --test integration stale_generation_notifications_do_not_revive_busy_or_closed_file_diagnostics -- --nocapture` | ok, 0.69s                                                       |
| `cargo test -p ide-lsp`                                                                                                                | lib: 348 passed, 2 ignored; integration: 354 passed, 40 ignored |
| `cargo fmt --all`                                                                                                                      | ok                                                              |
| `cargo clippy -p ide-lsp --all-targets -- -D warnings`                                                                                 | ok                                                              |

After restart, `servers()` is Ready and the closed file has no diagnostics.

## Files

- `crates/ide-lsp/src/handler.rs`
- `crates/ide-lsp/src/server.rs`
- `crates/ide-lsp/src/lib.rs`
- `crates/ide-lsp/src/pull.rs`
- `crates/ide-lsp/tests/integration/mock_server.rs`

review-lsp-minor-fixes item 3 was not implemented. `DocText::apply` was already merged and was not touched.
