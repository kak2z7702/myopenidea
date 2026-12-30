# Черновик PR: сжатая запись memray

Вторая из двух правок. Открыт 29 декабря: https://github.com/l0ng-ai/openidea/pull/14775. Ветка `perf/memray-aggregated` в форке, один коммит fa372cf2 от `upstream/main` 2b2847d3. С веткой perf (PR 14769) сливается без конфликта.

**Title:** `perf(profiler): open memray profiles without replaying every allocation`

**Description:**

```markdown
## What and why

After **Profile Allocations** on a Python program, nothing was shown for a long time: memray had recorded every allocation, and `memray transform` replayed them all to find the memory peak. A 10 s run that allocates a lot took 7 to 8 s to open.

The recording now keeps only the totals at the peak (memray's `AGGREGATED_ALLOCATIONS`), which is all the view shows, and opens in 0.1 s. memray before 1.7 doesn't have this format and records as before.

This has a cost:

- memray does the summing during the run, so the program runs slower and usually needs more memory while it is profiled. Run and opening together still take less time in every case measured.
- memray writes such a recording when tracking ends. A program that is killed (a second **Stop**, out of memory), crashes, or leaves through `os._exit` or `exec` now has no profile. Before, one opened from the unfinished file. The first **Stop** still leaves a profile. The error says why there is none, and the docs mention it.

## How it was verified

Measured on one machine (Linux x86-64, 4 cores, Python 3.11, memray 1.21.0) with the IDE's own launcher and `collect` (debug build). Programs with a fixed amount of work, medians of 3 or 4 runs, `main` → here:

| Program                          | Run           | Opening       | Together      | Peak memory of the program |
| -------------------------------- | ------------- | ------------- | ------------- | -------------------------- |
| Builds and parses JSON           | 3.3 → 4.3 s   | 2.4 → 0.1 s   | 5.7 → 4.4 s   | 41 → 67 MB                 |
| The same, holding 139 MB         | 2.8 → 4.5 s   | 4.6 → 0.1 s   | 7.6 → 4.6 s   | 175 → 419 MB               |
| Parses a log with a regex        | 1.6 → 1.8 s   | 1.8 → 0.1 s   | 3.4 → 1.8 s   | 24 → 21 MB                 |

- The run time with the new recording varies: a longer JSON run took 5.5–6.2 s on `main` and 7.5–10.8 s here.
- Results unchanged: the same functions in all three programs, and no function differs by more than 56 bytes. Two runs on `main` differ by up to 108 bytes.
- Two new tests, both fail on `main`: `a_busy_run_leaves_a_small_capture_with_the_same_peak` (the recording is over 10 times smaller, and the peak matches a full one) and `a_killed_run_says_why_it_has_no_profile`.
- The tests in `python_memray.rs` also pass with memray 1.7.0 and 1.8.0, and on Python 3.13. With 1.6.0 the nine existing ones pass; the two new ones need the new format.
- `cargo test -p ide-profiler`: 120 passed, 2 ignored (they need async-profiler). `cargo clippy -p ide-profiler --all-targets -- -D warnings` and `cargo fmt --all -- --check`: clean.
- Not run: the app itself, the rest of the workspace, macOS, and the docs site.

## Review focus

Whether losing the profile of a killed or crashed program is acceptable. If it isn't, the full recording has to stay, and with it the wait.

🤖 Generated with [Claude Code](https://claude.com/claude-code)
```
