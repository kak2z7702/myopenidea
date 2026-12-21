# Item 2: stdio MCP SSE rescan fix

## Bug still present?

Yes — before this change, `take_events` in `crates/ide-mcp/src/stdio.rs` called `buffer.windows(2).position(...)` from byte 0 on every `post_one` frame append, giving quadratic scan cost for large incomplete events.

## Files changed

- `crates/ide-mcp/src/stdio.rs` — introduced `SseEventScanner` with a `scan_pos` cursor; `post_one` uses it across frames; added `incremental_chunks_do_not_rescan_confirmed_prefix` regression test counting window checks.

## Test command and result

```
cargo test -p ide-mcp
```

```
running 12 tests (lib)
test stdio::tests::events_are_taken_whole_and_comments_skipped ... ok
test stdio::tests::incremental_chunks_do_not_rescan_confirmed_prefix ... ok
... (10 other lib tests) ...
test result: ok. 12 passed; 0 failed

running 22 tests (integration)
test result: ok. 22 passed; 0 failed
```

## Commit hash

`0856e9a12`
