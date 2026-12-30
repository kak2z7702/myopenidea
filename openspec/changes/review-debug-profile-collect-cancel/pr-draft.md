# Черновик PR

Первая из двух правок: чтение `perf script` потоком. Открыт 29 декабря: https://github.com/l0ng-ai/openidea/pull/14769. Ветка `fix/perf-script-stream` в форке, один коммит bb10f3ed от `upstream/main` 2b2847d3.

**Title:** `perf(profiler): don't hold the whole output of perf script in memory`

**Description:**

```markdown
## What and why

After a run under `perf` on Linux, the IDE read everything `perf script` printed into memory and parsed it once perf had exited. The text has no size limit: a minute of four busy threads gives 1.4 GB, and all of it stayed in memory until the profile opened.

The output is now parsed line by line from the pipe, while perf is still writing. Peak memory no longer grows with the length of the recording, and the profile opens sooner. The profile itself is the same.

## How it was verified

Measured on one machine (Linux x86-64, 4 cores, perf 6.8), `collect` built with optimizations, the recording made with the IDE's own `perf record -F 999 -g`. A debug build of a Rust program that builds, prints and parses nested data in 4 threads for 60 s: 122,634 samples, 1.4 GB of text. Three runs each:

|                                  | `main`        | Here         |
| -------------------------------- | ------------- | ------------ |
| Peak memory of the process       | 1383 MB       | 4 MB         |
| Time until the profile is ready  | 10.5–10.6 s   | 5.1–5.4 s    |

- The resulting `Profile`, saved as JSON, is byte-identical to the one from `main` for three recordings (78 MB, 720 MB and 1.4 GB of text).
- With the real perf, a damaged recording, a file that is no recording and a missing perf give the same error text as on `main`.
- Three new tests. They pin what must not change, so they pass with the old code too: `perf_warnings_do_not_block_its_output` (over 300 KB of warnings on stderr; it hangs if stderr is not read alongside stdout), `a_failed_perf_script_reports_its_error` and `perf_script_text_is_read_leniently` (invalid UTF-8, CRLF, frames without a symbol). The memory use itself has no test.
- `cargo test -p ide-profiler`: 121 passed, 2 ignored (they need async-profiler). `cargo clippy -p ide-profiler --all-targets -- -D warnings` and `cargo fmt --all -- --check`: clean.
- No visible change apart from the shorter wait.
- Not run: the app itself, the rest of the workspace, macOS and Windows (perf profiles are Linux only).

🤖 Generated with [Claude Code](https://claude.com/claude-code)
```
