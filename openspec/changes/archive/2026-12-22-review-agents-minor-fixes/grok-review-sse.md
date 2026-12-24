# Review: stdio MCP SSE scan (proposal item 2)

- Worktree: `/Users/alex/GolandProjects/myopenidea/.worktrees/rv-mcp-sse`
- Branch: `fix/review-mcp-sse-scan`
- Commit: `0856e9a12d50e4efc2764f8c1ec0bc3b55c35140`
- Diff base at review start: `upstream/main` (`9cc15b267`)
- Verdict: **APPROVE**

The branch is ready for a PR. No review commits were added. Nothing was pushed.

## What changed

`post_one` used to append each body frame to a `Vec<u8>` and call `take_events`, which searched for `\n\n` with `buffer.windows(2).position(...)` from byte 0. While a large event was incomplete, every frame rescanned the whole buffer.

The commit keeps one `SseEventScanner` for the stream. After an incomplete scan it stores `scan_pos = buffer.len() - 1`, so the next search starts at the last already-seen byte (one-byte overlap). After a drain it sets `scan_pos = 0`. Parsing of a complete block is unchanged: UTF-8 lossy decode, `\r\n` → `\n`, skip comments and non-`data:` fields, join `data:` lines.

Only `crates/ide-mcp/src/stdio.rs` changed.

## Correctness

Checked against the listed cases, including a temporary persistent-scanner probe that was reverted afterwards:

| Case                                                          | Result                                                                                                  |
| ------------------------------------------------------------- | ------------------------------------------------------------------------------------------------------- |
| Complete events in one buffer and across frames               | Same `data` payloads as before                                                                          |
| Comments (`: …`) and non-`data:` fields                       | Skipped; empty `data` still omitted                                                                     |
| `\r\n` line endings when the blank line still contains `\n\n` | Still normalised after the block is taken                                                               |
| Leftover partial event                                        | Remains in the buffer                                                                                   |
| `\n` split across frames (`…\n` then `\n`)                    | Found because of the one-byte overlap                                                                   |
| Scanner reset after drain                                     | Next event is searched from the new buffer start, including a terminator that a stale cursor would skip |
| Incomplete large event                                        | Search resumes at the tail; confirmed prefix is not rescanned from 0                                    |

`\r\n\r\n` still does not terminate an event, because the parser still looks only for `\n\n`. That matches the previous code. The IDE server writes `event: message\ndata: …\n\n`.

`window_checks` and `reset_window_checks` are `#[cfg(test)]`. Production builds do not carry the counter.

## Regression test

`incremental_chunks_do_not_rescan_confirmed_prefix` feeds a 12 800-byte incomplete `data:` payload in 64-byte frames and asserts that window checks stay below `payload_len * 3`.

- On this commit the test passed.
- With `find_event_boundary` temporarily forced to start at 0 (the old algorithm), the same test failed: `too many window checks (1287400) for 12800 payload bytes`.
- The counter is incremented in the real scan loop, so the assertion is tied to work done, not to a duplicated copy of the algorithm.

The test is a valid guard against quadratic rescans. It is smaller than the proposal’s 8 MiB / 16 KiB timing sketch; the window-check bound is a stricter and less flaky check of the same property.

## Scope

No unrelated files, no production debug counters, no change to JSON relay, `answered`, or non-stream bodies. The old `take_events(&mut Vec<u8>)` remains as a `#[cfg(test)]` helper that builds a fresh scanner, so the original parse test still runs.

## Tests

```
cargo fmt --all --check
cargo test -p ide-mcp
```

- `cargo fmt --all --check`: clean
- lib: 12 passed
- `tests/server.rs`: 22 passed
- doc-tests: 0

## Remaining risks

- The committed suite does not lock the persistent-scanner cases for a `\n` split across frames, drain-then-next-event, or `\r\n` plus a split terminator. Those paths were exercised in this review and behaved correctly; they are untested on the branch.
- The original parse test still goes through the stateless helper, which always starts at `scan_pos = 0`.
- After this review started, `upstream/main` moved to `71e38d58e` (two commits: database row colors, editor reformat). Neither touches `crates/ide-mcp/src/stdio.rs`. Rebase before opening a PR if the target branch must be current.
- `\r\n\r\n`-only SSE streams remain unsupported, as on `main`.
