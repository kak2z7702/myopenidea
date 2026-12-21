# Agent log: review-java-duplicates-memory

## Worktree

- Path: `/Users/alex/GolandProjects/myopenidea/.worktrees/rv-java-duplicates`
- Branch: `fix/review-java-duplicates-memory`
- Base: `e3000ccf7` (`upstream/main` at start)
- Commit: `7ccaf8384a0c70e424a0079dea5eaecd22d7a2a0`
- Not pushed. No PR.

## Bug confirmation

Re-read `crates/ide-analysis/src/duplicates.rs` on this tree before editing. The bug was still present:

- `Tokenized` kept a full `text` copy plus `tokens` and `prefix` until the search finished.
- `find_duplicates` built `HashMap<u64, Vec<(u32, u32)>>` with one heap allocation per distinct token window.
- There was no token budget, only cancellation, `MAX_GROUPS`, and `MAX_BUCKET`.

## What changed

Files:

- `crates/ide-analysis/src/duplicates.rs`
- `crates/ide-analysis/src/lib.rs`
- `crates/ide-host/src/ops/analysis.rs`

Behaviour:

- Count tokens while tokenising. Above `MAX_TOKENS` (2_000_000) the run refuses with `IdeError::invalid` and asks to narrow the scope. Sampling was not used, so a project under the limit still yields the same groups.
- The window index is a sorted `Vec<(hash, file, position)>`. Equal hashes are adjacent; `MAX_BUCKET` still takes the first 64 positions in file/position order.
- `Tokenized` no longer stores `text`. Reported fragments reload the file through the same loader (unsaved buffers included) and cache that text per reported file.
- `find_duplicates` now returns `IdeResult<DuplicatesReport>` so the existing Locate Duplicates error path can show the refusal. Cancelled runs still return a report with `cancelled: true`.

The proposal left the token limit and the refusal UI copy as open questions. This change uses 2_000_000 tokens and the backend error string above. No frontend strings were added.

## Tests

`cargo test -p ide-analysis` in the worktree (`CARGO_TARGET_DIR` unset, so `target/` is this worktree's own):

```
running 13 tests
...
test duplicates::tests::refuses_when_the_token_budget_is_exceeded ... ok
test duplicates::tests::report_fragments_reload_text_after_tokenising ... ok
test duplicates::tests::finds_renamed_copies_when_anonymised ... ok
test duplicates::tests::exact_mode_needs_equal_names ... ok
test duplicates::tests::three_copies_form_one_group_and_min_size_applies ... ok
test duplicates::tests::repeats_within_one_file_do_not_overlap ... ok
test duplicates::tests::cancelled_runs_report_it ... ok
...
test result: ok. 13 passed; 0 failed; 0 ignored; 0 measured; 0 filtered out
```

Existing duplicate-group tests stayed green. The budget test fails on the old unbounded path. The reload test checks that fragment text still matches after texts are dropped, and that reported files are loaded again.

`cargo fmt --all` was run on the changed tree. `cargo check -p ide-host` succeeded after the `find_duplicates` signature change.

Not run: peak RSS on a large repository, `pnpm eval`, frontend tests.
