# Agent log — review-core-remote-channel-leak

## Worktree

- Path: `.worktrees/rv-remote-channel`
- Branch: `fix/review-remote-channel-leak` from `upstream/main` @ `08cd76e6a`
- `git fetch upstream main` then `git worktree add`. Branch and worktree did not exist. No existing `.worktrees/*` directory was modified
- Not pushed. No PR. No commit: the bug is already gone on this tree

## Bug check on that tree

The proposal describes `peer_channel_sink` dropping `ChannelSignal::End`, so `Connection.channels` kept every streaming argument for the life of the connection.

On `upstream/main` that path is already fixed by `6d11dc464` (`fix(remote): release a streaming argument once the server ends it (#11017)`), which is an ancestor of HEAD:

- `peer_channel_sink` (`crates/ide-host/src/rpc.rs`) forwards `ChannelSignal::End(id)` as notification `channelEnd` `{ id }`
- Unclaimed channels (command never took them) are ended before the `invoke` reply
- Desktop `ClientHandler::on_notification` removes the entry from the same `Channels` map `Connection` uses (`src-tauri/src/remote_dev.rs`)
- The phone handler does the same (`mobile/src/lib.rs`)
- `src/platform/remote.ts` `encodeArgs` unregisters the original Tauri callback for every routed channel, including `search_start` and `gh_*`
- `PROTOCOL_VERSION` is 5; the merged fix did not raise it
- Docs already list `channelEnd` (`docs/en/contribute/architecture/remote.mdx`, `docs/zh/...`)
- Existing tests: `crates/ide-host/tests/integration/rpc.rs` waits for `channelEnd` after Find in Files, after an unclaimed channel, and keeps a live run channel until the command drops it; `src/platform/remote.test.ts` checks callback release for `search_start`

Disconnect: `Connections::disconnect` removes the window's `Connection` and calls `peer.kill()`. Dropping the connection drops its `channels` map. That was already true of the leaked design (the leak was during a live session). After #11017, channels are also released when the server ends them, while the session is still up.

## Decision

Stop with no code. The decided fix is already on `upstream/main`. No test was added, no crate tests / fmt / clippy were run, bindings were not regenerated.
