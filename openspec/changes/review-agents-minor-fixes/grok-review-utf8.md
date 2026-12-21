# Review: Claude Code stdout non-UTF-8 (proposal item 1)

- Worktree: `/Users/alex/GolandProjects/myopenidea/.worktrees/rv-claude-utf8`
- Branch: `fix/review-claude-stdout-utf8`
- Original commit: `3d2c1b89d81a34e969a25eb0cc48d9d2f26f19e9`
- Review commit: `d056655487281b4ee6196addacaabd701b7d9881`
- Diff base at review start: `upstream/main` (`08cd76e6a`, merge-base of the branch)
- Verdict: **APPROVE**

The branch is ready for a PR. One review commit was added. Nothing was pushed.

## What changed

Session stdout, `discover`, and `control` used `BufReader::lines()`. `next_line()` returns `InvalidData` for a non-UTF-8 line. The session reader mapped that to EOF with `l.ok().flatten()`, called `end()` / `on_exit`, and the turn failed with "Claude Code exited". `discover` propagated the same error through `?`.

The branch now reads raw lines with `read_until(b'\n')`, parses JSON from the bytes, and decodes any other non-empty line with `ide_jsonrpc::output::decode` / `trim_line_end`. Session diagnostics still go to `keep_output` and `on_stderr`. Discover initialize logs stray lines through its existing `on_stderr` callback, which already stores the process tail.

Only `crates/ide-agent/src/native/claude/mod.rs` and `tests.rs` changed. Items 2–4 (SSE scan, subagent save, MCP discovery) are untouched.

## Correctness

| Case                                                   | Result                                                                 |
| ------------------------------------------------------ | ---------------------------------------------------------------------- |
| Non-UTF-8 stdout line, then a valid `control_response` | Session stays up; later `session/set_config_option` still gets a reply |
| Valid JSON after the junk line                         | Parsed with `serde_json::from_slice`, including a trailing newline     |
| JSON longer than stderr `MAX_LINE` (8 KiB)             | Read and parsed in full; the 8 KiB cap is not applied                  |
| Stray non-JSON line                                    | Decoded and logged; empty lines skipped                                |
| Discover initialize                                    | Same raw-line reader; non-UTF-8 no longer fails `control`              |
| Discover diagnostic tail                               | Each stray line is stored once                                         |
| EOF / I/O error                                        | Still ends the reader, as before                                       |
| Kill during a session read                             | `select!` still cancels the wait                                       |

`read_until` is unbounded, as `lines()` was. That is required for protocol JSON; the proposal says not to apply `read_lines`' 8 KiB stderr cap to stdout JSON. A process that writes a huge line with no newline can still grow memory, same as on `main`.

Discover `get_settings` still passes no diagnostic logger, matching the old skip of non-JSON lines. Initialize is the path that fills the tail used by `refused_root`.

## Review fix

On `3d2c1b89d`, discover initialize passed both `&output` and `&on_stderr` into `emit_stdout_diagnostic`. Discover's `on_stderr` is `keep_output`, so each stray stdout line was stored twice in the 20-line tail. That could push out a later stderr line, including the root-bypass refusal.

`d05665548` records the line only through `on_stderr`. Session logging is unchanged: `keep_output` plus the shim's `on_stderr`.

The original session test only checked that `session/new` succeeded. The review commit also:

- sends a later control request after `session/new`
- checks that the reader yields the junk line, then a JSON line longer than 8 KiB
- checks that discover stores a diagnostic once
- runs discover against a fake CLI that writes `b"\xff\xfe junk\n"` first

## Regression test

`non_utf8_stdout_does_not_end_session` uses a fake `Cli` whose stdout is `b"\xff\xfe junk\n"` before any control reply.

- On `upstream/main`'s reader, with this test kept: **failed** with `Claude Code exited`.
- On `3d2c1b89d`: **passed**.
- On `d05665548`, including the later `mode=plan` request: **passed**.

## Scope

No changes under `ide-mcp`, task persistence, or MCP discovery files. Stderr still uses `ide_jsonrpc::output::read_lines`.

## Tests

Worktree `target/`; `CARGO_TARGET_DIR` unset.

```
cargo fmt --all --check
cargo test -p ide-agent
```

- `cargo fmt --all --check`: clean
- lib: 883 passed, 6 ignored
- doc-tests: 0

## Remaining risks

- Stdout lines are still unbounded, as with the previous `lines()` reader. Stderr remains capped at 8 KiB.
- Discover `get_settings` still skips stray stdout lines without recording them.
- The Windows code-page path of `decode` was not exercised on this Mac; invalid bytes become UTF-8 replacement characters here.
- After this review started, `upstream/main` moved to `e3000ccf7` (12 commits). Rebase before opening a PR if the target branch must be current.
- The original trigger (non-UTF-8 from `claude.cmd` or a launcher) was not reproduced against a real CLI.
