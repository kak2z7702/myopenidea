# Черновик PR: Claude Code и веб-версия

Открыт 31 декабря: https://github.com/l0ng-ai/openidea/pull/15787. Ветка `fix/claude-ide-web-server` в форке.

**Title:** `fix(web): let Claude Code connect to openidea-server --web windows`

**Description:**

````markdown
## What and why

`claude` in a terminal could not connect to a project window of `openidea-server --web`. The web server starts the MCP services itself, and that code never enabled the Claude Code connection that the desktop app and the remote server have.

It is one line in `web_server::start`, so it also covers the web server that the desktop app runs (Settings › Tools › Web Server). `claude` has to run on the machine of the server, for example in the web IDE's terminal. As in the other modes, a project in Restricted Mode is not offered and the setting turns it off.

This is one of the two gaps I mentioned in #10417.

## How it was verified

- New test `claude_code_can_connect_to_a_web_window` runs the real `openidea-server --web`, opens a project as a browser does and looks for the window's lock file. It fails without the fix ("the window is not announced") and passes here. It also checks that the file is gone after the server stops.
- `cargo test -p ide-host --lib -- web_server`: 26 passed.
- `cargo clippy -p ide-host --all-targets -- -D warnings` and `cargo fmt --all --check`: clean.
- In the web IDE on Linux, with Claude Code 2.1.358 and a stub model API: `claude` connected and got the file and the selection of the editor.
- Not tried: the web server of the desktop app, macOS and Windows. The new test runs on Unix only.

No visible change.

🤖 Generated with [Claude Code](https://claude.com/claude-code)
````
