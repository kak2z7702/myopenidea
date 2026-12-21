# Agent log — review-net-status-line-ending-reads

## Worktree

- Path: `.worktrees/rv-vcs-status-eol`
- Branch: `fix/review-vcs-status-eol` from `upstream/main` @ `bae6da214`
- Fetched `upstream/main` before creating the worktree
- Branch and worktree did not exist. No existing `.worktrees/*` directory was modified
- `CARGO_TARGET_DIR` unset; cargo output is this worktree's `target/`
- Product code in the main workspace was not edited. The log is not committed
- Nothing was pushed. No PR was opened

## Bug confirmed on that tree

- `line_ending_candidates` (`crates/ide-vcs/src/status.rs`) loaded the index and called `std::fs::read` on every worktree-modified regular file, then checked `contains(b'\r')`. There was no cache
- The gitoxide handle is already cached in `repo.rs`. The repeated cost for this change is the CRLF file read, not a second index parse
- The check was not skipped when `eol`/`text`/`core.autocrlf` were unset

## Before the fix

The read counter and the two new tests were added first. Old code still always read the file.

`cargo test -p ide-vcs --lib -- a_line_ending_only_change_is_not_listed a_second_status_does_not_reread_an_unchanged_file_for_the_crlf_check changing_content_or_the_index_invalidates_the_cached_crlf_answer crlf_compaction_matches_the_original_byte_filter -- --test-threads=1`

```
running 4 tests
test status::tests::crlf_compaction_matches_the_original_byte_filter ... ok
test status::tests::a_line_ending_only_change_is_not_listed ... ok
test status::tests::a_second_status_does_not_reread_an_unchanged_file_for_the_crlf_check ... FAILED
test status::tests::changing_content_or_the_index_invalidates_the_cached_crlf_answer ... FAILED

failures:

---- status::tests::a_second_status_does_not_reread_an_unchanged_file_for_the_crlf_check stdout ----
assertion `left == right` failed: an unchanged file is not read again for the CRLF check
  left: 2
 right: 1

---- status::tests::changing_content_or_the_index_invalidates_the_cached_crlf_answer stdout ----
assertion `left == right` failed: the unchanged CRLF file is not read again
  left: 2
 right: 1

test result: FAILED. 2 passed; 2 failed; 0 ignored; 0 measured; 148 filtered out; finished in 2.32s
```

Existing CRLF tests kept their previous results: `crlf.js` stayed hidden, `edited.js` and `raw.txt` stayed listed, scoped status of `crlf.js` stayed empty.

The invalidation test was later narrowed to status results after a content change and after an index blob change. The re-read assertion lives in the second-status test.

## Fix

- `Repo` holds a bounded `LineEndingCache` (4096 paths)
- For each modified regular file the check stats the path. On a reliable match (mtime, size, and Unix ctime) it reuses the cached CR flag and CRLF-normalized hash
- The candidate answer is recomputed against the current index `entry.id` and mode, so an index change does not reuse a stale yes/no
- Stat is treated as unreliable when mtime is missing or newer than one second; those files are read and not cached
- Content or stat changes miss the cache and read again
- The final `git diff --numstat`, partially staged handling, and Restricted Mode skip are unchanged
- The check is still run when `eol`/`text`/`core.autocrlf` are unset

## After the fix

Same filtered command:

```
test status::tests::crlf_compaction_matches_the_original_byte_filter ... ok
test status::tests::a_line_ending_only_change_is_not_listed ... ok
test status::tests::a_second_status_does_not_reread_an_unchanged_file_for_the_crlf_check ... ok
test status::tests::changing_content_or_the_index_invalidates_the_cached_crlf_answer ... ok

test result: ok. 4 passed; 0 failed; 0 ignored; 0 measured; 148 filtered out; finished in 5.68s
```

Then:

- `cargo test -p ide-vcs` — lib 152 passed; integration 434 passed, 3 ignored; other crate tests passed
- `cargo fmt --all`
- `cargo clippy -p ide-vcs --all-targets -- -D warnings` — passed

Existing CRLF tests still pass with the same listed paths: `["edited.js", "raw.txt"]`, scoped `crlf.js` empty.

## Commit

- `23680fa3b088454fd352aa0eee337dbde2e78393` `fix(vcs): avoid rereading unchanged files for the CRLF check`

## Not verified

- Criterion bench of `status()` on 5,000 modified LF files (`pnpm perf:rust`) was not run
- Wall-clock status time was not measured
