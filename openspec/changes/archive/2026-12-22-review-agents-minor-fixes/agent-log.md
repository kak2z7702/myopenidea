# Item 1: Claude stdout non-UTF-8

## Worktree

- Path: `.worktrees/rv-claude-utf8`
- Branch: `fix/review-claude-stdout-utf8`
- Base: `upstream/main` @ `08cd76e6a`

## Bug confirmed

`BufReader::lines()` / `next_line()` returned `InvalidData` on `b"\xff\xfe junk\n"`; session reader mapped errors to EOF via `l.ok().flatten()`, ending the session with "Claude Code exited".

### Before fix (`cargo test -p ide-agent non_utf8_stdout_does_not_end_session`)

```
thread 'native::claude::tests::non_utf8_stdout_does_not_end_session' panicked at crates/ide-agent/src/native/claude/tests.rs:2260:5:
session should survive non-UTF-8 stdout: Err(Server { code: -32603, message: "Claude Code exited", data: None })

test result: FAILED. 0 passed; 1 failed; 0 ignored; 0 measured; 885 filtered out
```

### After fix

```
test native::claude::tests::non_utf8_stdout_does_not_end_session ... ok

test result: ok. 1 passed; 0 failed; 0 ignored; 0 measured; 885 filtered out
```

## Changes

- `crates/ide-agent/src/native/claude/mod.rs`: read stdout with `read_until(b'\n')`, parse JSON from bytes, decode diagnostic lines via `ide_jsonrpc::output::decode` (session reader and `discover` / `control`).
- `crates/ide-agent/src/native/claude/tests.rs`: `NonUtf8Stdout` fake `Cli` + `non_utf8_stdout_does_not_end_session`.

## Verification

| Command                                                  | Result                     |
| -------------------------------------------------------- | -------------------------- |
| `cargo test -p ide-agent`                                | ok (880 passed, 6 ignored) |
| `cargo fmt --all`                                        | ok                         |
| `cargo clippy -p ide-agent --all-targets -- -D warnings` | ok                         |

## Scope

Only item 1 implemented. Items 2–4 (SSE buffer, subagent save, MCP discovery) not touched.
