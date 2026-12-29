# Черновик PR: пункт 2, длинные строки ClickHouse

Открыт 29 декабря по слову Алекса: https://github.com/l0ng-ai/openidea/pull/14821. Текст в PR совпадает с этим. Ветка `fix/clickhouse-row-reader-linear` в форке, один коммит 2adfbe8d от `upstream/main` 2b2847d3.

Выигрыш заметен только на ячейках от 20 МБ. Алекс знает об этом и 29 декабря решил готовить PR.

**Title:** `perf(database): read long ClickHouse rows in linear time`

**Description:**

````markdown
## What and why

A ClickHouse result row with a very large cell took longer to read the longer it was: until the end of the row arrived, every network chunk made the reader search and copy everything received so far. A 50 MiB cell took 5 to 7 seconds instead of under 1 on a fast connection.

Each chunk is now searched once, the way `ClickhouseLines` in `workspace_input.rs` already does it. Cells up to about 10 MiB were fast enough before, so most queries won't feel different.

## How it was verified

`DbManager::execute` of a one-row, one-cell query against a real ClickHouse 25.8 in Docker on the same machine (Linux x86-64, 4 cores, optimized build), over HTTP and HTTPS, with the network limited by `tc`. Time of the whole query in seconds, all runs (6 without a limit, 4 at 1 Gbit/s, 2 at 100 Mbit/s):

| Cell   | No limit: `main` | Here      | 1 Gbit/s: `main` | Here      | 100 Mbit/s: `main` | Here      |
| ------ | ---------------- | --------- | ---------------- | --------- | ------------------ | --------- |
| 5 MiB  | 0.06–0.09        | 0.03–0.06 | 0.08–0.10        | 0.08      | 0.46               | 0.45–0.46 |
| 10 MiB | 0.16–0.23        | 0.07–0.10 | 0.17–0.20        | 0.14–0.17 | 0.94–0.97          | 0.92      |
| 20 MiB | 0.62–0.80        | 0.13–0.19 | 0.58–0.78        | 0.32–0.34 | 1.91–1.92          | 1.86–1.87 |
| 50 MiB | 5.3–6.6          | 0.33–0.53 | 5.2–5.8          | 0.82–0.97 | 6.5–7.1            | 4.7–4.8   |

- At 100 Mbit/s a 20 MiB cell used 1.5 s of CPU time on `main` and 0.15 s here.
- 100 rows of 1 MiB each: the same time within the spread of the runs.
- New test `a_long_row_is_read_in_linear_time`: a 4 MiB cell in 1 KiB chunks. It hits its 10 s limit on `main` and takes 0.02 s here (debug build).
- Results unchanged: a temporary test, not in this PR, fed 200,000 generated responses to the old and the new code in random chunks (blank lines, CRLF, broken rows, errors in the middle of a response, later pages and row limits). Rows, columns and error texts were identical.
- `cargo test -p ide-db`: 454 passed, 29 ignored (they need a database server or other setup). `cargo clippy -p ide-db --all-targets -- -D warnings` and `cargo fmt --all -- --check`: clean.
- No visible change apart from the shorter wait.
- Not run: the app itself, the rest of the workspace, macOS and Windows.

🤖 Generated with [Claude Code](https://claude.com/claude-code)
````
