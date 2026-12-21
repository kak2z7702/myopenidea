# Agent log — review-net-ws-unbounded-queue

## Worktree

- Path: `.worktrees/rv-ws-queue`
- Branch: `fix/review-ws-unbounded-queue` from `upstream/main` @ `4658d5bab`
- `git fetch upstream main` then `git worktree add`. Branch and worktree did not exist. No existing `.worktrees/*` directory was modified
- `CARGO_TARGET_DIR` unset; cargo output is this worktree's `target/`
- Not pushed. No PR

## Bug confirmed on that tree

- `serve_ws_session` (`crates/ide-host/src/web_server/mod.rs`) created `mpsc::unbounded_channel::<ServerMessage>()` and the writer had no write-progress timeout
- `rpc::serve` (`crates/ide-host/src/rpc.rs`) called `Peer::connect` (unbounded, no write timeout). The daemon path already used `Peer::connect_bounded`

## Before the fix

`cargo test -p ide-host --lib -- stopped_reader_is_unsubscribed_within_the_outbound_byte_budget stdio_client_that_stops_reading_disconnects_when_a_write_stalls stdio_write_timeout_does_not_fire_while_bytes_are_accepted --test-threads=1`

```
test rpc::tests::stdio_client_that_stops_reading_disconnects_when_a_write_stalls ... FAILED
test rpc::tests::stdio_write_timeout_does_not_fire_while_bytes_are_accepted ... ok
test web_server::tests::stopped_reader_is_unsubscribed_within_the_outbound_byte_budget ... FAILED

failures:

stdio_client_that_stops_reading_disconnects_when_a_write_stalls:
stdio client stayed connected after writes stopped making progress: Elapsed(())

stopped_reader_is_unsubscribed_within_the_outbound_byte_budget:
assertion `left == right` failed: still subscribed after 4098 events; budget is 4096 slots
  left: 1
 right: 0

test result: FAILED. 1 passed; 2 failed; 0 ignored; 0 measured; 1200 filtered out; finished in 0.77s
```

The slow stdio reader (bytes still being accepted) passed on the old unbounded transport, which has no write timeout to fire.

## Fix

- WebSocket session queue is bounded by the daemon slot budget (`64 KiB` slots, `MAX_MESSAGE_LEN / 64 KiB` = 4096). Events, responses, channel frames, Ping, and the Superseded Close all take permits. Overflow cancels the session: both tasks end, the hub subscription is dropped, and in-flight `request` ids are cancelled. Individual events are not dropped
- Writes go through `WriteProgress`: a write, flush, or shutdown that accepts no bytes for 10 seconds fails. A write that keeps accepting bytes resets that deadline
- `Hello` / `Superseded` is unchanged when the old queue has room: Superseded text, then a bounded Close, then the reader exits. `webBridge.ts` was not edited. Reconnect still does not restore missed terminal output
- `rpc::serve` (`--stdio`, and non-Unix `--attach`) uses `Peer::connect_bounded` with the existing 10s write-progress timeout. `serve_scoped` still uses `Peer::connect`. `src-tauri/src/mobile.rs` was not edited
- No idle/pong policy that disconnects a client which is still making progress and is inside the byte budget

## After the fix

Same three tests plus the two `WriteProgress` tests: 5 passed, 0 failed, finished in 0.71s.

Then `cargo test -p ide-host --lib -- web_server:: rpc::`: 31 passed, 0 failed, finished in 0.65s (includes the existing Superseded tab test and the websocket end-to-end test).

Then `cargo test -p ide-host --lib`: 1199 passed, 0 failed, 6 ignored, finished in 39.17s.

`cargo fmt --all`. `cargo clippy -p ide-host --all-targets -- -D warnings` finished clean.

## Not changed

- `crates/ide-jsonrpc`: stdio uses the existing `Peer::connect_bounded`. No shared API change, and `review-lsp-hung-server-unbounded-queue` was not implemented
- `src-tauri/src/mobile.rs` and `rpc::serve_scoped` stay unbounded
- `crates/ide-host/src/lib.rs`, `crates/ide-ssh`, locales, and `src/platform/webBridge.ts`
- No policy that disconnects an active slow client beyond queue overflow and a stalled write
- Integration tests under `crates/ide-host/tests/` were not run (separate large target). Library tests, including `rpc` and `web_server`, passed
- RSS was not measured
