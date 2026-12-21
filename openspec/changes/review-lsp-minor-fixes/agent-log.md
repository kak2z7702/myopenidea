# Item 1 — DocText::apply

## Worktree

- Path: `.worktrees/rv-lsp-doctext`
- Branch: `fix/review-lsp-doctext-apply` from `upstream/main` @ `c79491561`
- Commit: `5f341605c` `fix(lsp): rescan only the edited span for line starts`
- Not pushed. No pull request.

## Before

`DocText::apply` called `reindex_from(range.start.line + 1)`, which dropped later line starts and scanned every byte from the edited line to the end of the text.

`cargo test -p ide-lsp text::tests` (before the algorithm change):

- `apply_line_index_matches_full_rescan` passed. Insertions, deletions, CRLF, a multiline replacement, and a non-BMP edit already matched a full rescan of the resulting text.
- `apply_small_insert_does_not_scan_the_tail` failed: inserted one byte at column 1 but scanned 50008 bytes; the tail after the edit is 50006 bytes (`left: 50008`, `right: 1`).
- 5 passed, 1 failed.

## Change

After `replace_range`, `reindex_edit` scans newlines with `memchr` only in `start..start + inserted_len` and shifts later line starts by the byte delta. The document stays a `String`. UTF-16 columns, CRLF, and multiline replacements keep the same text and line index, including characters outside the BMP.

## After

| Command                                                | Result                                                          |
| ------------------------------------------------------ | --------------------------------------------------------------- |
| `cargo test -p ide-lsp text`                           | 13 lib tests passed; 8 integration tests passed                 |
| `cargo test -p ide-lsp`                                | lib: 344 passed, 2 ignored; integration: 353 passed, 40 ignored |
| `cargo fmt --all`                                      | ok                                                              |
| `cargo clippy -p ide-lsp --all-targets -- -D warnings` | ok                                                              |

A one-byte insert now records 1 scanned byte. A deletion records 0. A multiline replacement records only the replacement's length.

## Not touched

Items 2 (`release_transient`), 3 (`combine`), and 4 (`read_message_or_noise`) were not implemented. `crates/ide-lsp/src/server.rs`, `crates/ide-jsonrpc`, and `crates/ide-lsp/benches/did_change.rs` are unchanged from `upstream/main`.

# Item 3 — combine diagnostics

## Worktree

- Path: `.worktrees/rv-lsp-combine`
- Branch: `fix/review-lsp-combine-diagnostics` from `upstream/main` @ `22474af1d`
- Commit: `8a7b208f1` `fix(lsp): keep distinct diagnostics when combining lists`
- Not pushed. No pull request.

## Current path on `upstream/main`

`Server::combine` (`crates/ide-lsp/src/server.rs`) cloned the pushed list, then for each pulled diagnostic ran `items.contains(d)` and appended a clone when missing. `lsp_types::Diagnostic` equality includes `related_information` and `data`. Order was pushed items first, then unseen pulled items. The combined list was stored as `items.clone()` and returned as `items`. There was no candidate index.

The stop condition (already indexes candidates, requires full equality, and preserves order) was not met, so the candidate index was added.

## Before

`cargo test -p ide-lsp --lib combine_keeps_diagnostics_that_share_range_but_differ_in_related_information_or_data -- --nocapture` on the worktree after adding the test and before changing `combine`:

```
running 1 test
test server::tests::combine_keeps_diagnostics_that_share_range_but_differ_in_related_information_or_data ... ok

test result: ok. 1 passed; 0 failed; 0 ignored; 0 measured; 351 filtered out; finished in 0.00s
```

The equality test passed before the index change because `contains` already used full `Diagnostic` equality. A narrow key of `(range, severity, code, source, message)` would have dropped the later items; that key is not what `main` used.

## Change

`combine` now looks up pulled diagnostics in a `HashMap` keyed by `(range, severity, code, source, message)`, then requires full `Diagnostic` equality, including `related_information` and `data`. Pushed order is kept; unseen pulled items are appended in their original order. The stored list is still a `Vec<Diagnostic>` clone; `emit_diagnostics` is unchanged. No `Arc<Vec<_>>`. No UTF-16 or position change. No performance-budget change. No benchmark was run.

## After

| Command                                                | Result                                                          |
| ------------------------------------------------------ | --------------------------------------------------------------- |
| `cargo test -p ide-lsp`                                | lib: 350 passed, 2 ignored; integration: 355 passed, 40 ignored |
| `cargo fmt --all`                                      | ok                                                              |
| `cargo clippy -p ide-lsp --all-targets -- -D warnings` | ok                                                              |

The same equality test passed after the index change.

## Not touched

Items 1 (`DocText::apply`), 2 (`release_transient`), and 4 (`read_message_or_noise`) were not implemented. `crates/ide-lsp/src/text.rs`, `crates/ide-jsonrpc`, `crates/ide-lsp/src/pull.rs`, `crates/ide-lsp/src/handler.rs`, and `perf/budgets.json` are unchanged from `upstream/main`. The main workspace product tree was not edited. `.worktrees/rv-mcp-settings` was not touched. The log was not committed.

# Item 4 — long stdout before first LSP header

## Worktree

- Path: `.worktrees/rv-lsp-stdout`
- Branch: `fix/review-lsp-long-stdout` from `upstream/main` @ `4bf760a84`
- Commit: `c6d9ee611` `fix(lsp): skip a long stdout line before the first LSP header`
- Not pushed. No pull request.

## Before

On `upstream/main`, `read_message_or_noise` checked `n >= MAX_HEADER_LINE` before treating a pre-header line as noise. A 20 000-byte non-header line (first 8 KiB without `\n`) returned `InvalidData("header line too long")`.

`cargo test -p ide-jsonrpc long_noise_line_before_the_first_message_is_skipped -- --nocapture` after adding the test, before the fix:

```
running 1 test

thread 'tests::framing_tests::long_noise_line_before_the_first_message_is_skipped' panicked at crates/ide-jsonrpc/src/tests.rs:154:25:
called `Result::unwrap()` on an `Err` value: Custom { kind: InvalidData, error: "header line too long" }
test tests::framing_tests::long_noise_line_before_the_first_message_is_skipped ... FAILED

test result: FAILED. 0 passed; 1 failed; 0 ignored; 0 measured; 38 filtered out
```

## Change

In `read_message_or_noise`, when no header has been seen and the line is not a header, report the first chunk to `on_noise`, then stream-discard the rest until `\n` in 4 KiB chunks bounded by `MAX_MESSAGE_LEN`. The hard 8 KiB error remains only inside a header block. `Peer::connect` and the hung-server queue are unchanged.

## After

| Command                                                                         | Result    |
| ------------------------------------------------------------------------------- | --------- |
| `cargo test -p ide-jsonrpc long_noise_line_before_the_first_message_is_skipped` | ok        |
| `cargo test -p ide-jsonrpc`                                                     | 39 passed |
| `cargo fmt --all`                                                               | ok        |
| `cargo clippy -p ide-jsonrpc --all-targets -- -D warnings`                      | ok        |

## Not touched

Items 1 (`DocText::apply`), 2 (`release_transient`), and 3 (`combine`) were not implemented. `crates/ide-lsp`, `perf/`, and other crates are unchanged from `upstream/main`. The main workspace product tree was not edited. The log was not committed.
