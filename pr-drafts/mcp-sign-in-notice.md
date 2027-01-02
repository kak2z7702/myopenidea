<!-- Not opened. Branch feat/mcp-sign-in-notice at fb855fe07. Waits for Alex's yes. -->

# feat(agents): say when the sign-in to an MCP server expired

## What and why

Before: when the sign-in to an MCP server expired, new agent sessions silently started without it. The agent had no tools of that server, and only the server's page in Settings said why.

After: a notification names the server and says that agents work without its tools. **Sign In…** opens that server in **Settings › Agents › MCP › External Servers**, where you sign in again. Nothing opens in the browser by itself.

It shows once per server, when a session starts or goes on without it, and again only if a later sign-in expires too. After a restart of OpenIDEA it can show once more.

A further part of #9191, after #15963 and #16144.

## How it was verified

| Before                                                                                                                                                  | After                                                                                                                                                         | After **Sign In…**                                                                                                                              |
| ------------------------------------------------------------------------------------------------------------------------------------------------------- | ------------------------------------------------------------------------------------------------------------------------------------------------------------- | ----------------------------------------------------------------------------------------------------------------------------------------------- |
| ![Before: only the task's own notification](https://raw.githubusercontent.com/kak2z7702/myopenidea/90cb1e1d1cca69e7270383edf246637d0706c08f/before.png) | ![After: a notification about the expired sign-in](https://raw.githubusercontent.com/kak2z7702/myopenidea/90cb1e1d1cca69e7270383edf246637d0706c08f/after.png) | ![Settings opened at that server](https://raw.githubusercontent.com/kak2z7702/myopenidea/90cb1e1d1cca69e7270383edf246637d0706c08f/settings.png) |

- In the desktop app on Linux, with a fake MCP server and a script as the agent: after the sign-in expired, the next session showed the notification and the two after it did not. **Sign In…** opened Settings at the right one of two servers. After signing in and a second expiry it showed again.
- New tests: an expired sign-in is told once until the next one, and not for a disabled server; the notification opens the server's page and only the project window shows it; the page selects that server even when the list was filtered.
- `cargo test -p ide-host --lib` for `mcp_oauth` (15) and `rpc` (10), `vitest run src/features/agents` (2473) and `src/platform`, clippy, oxlint, oxfmt, type check and knip pass.
- Not tried: macOS, Windows, remote development and a real MCP server.

## Review focus

- **When it is noticed.** OpenIDEA learns about it when it renews the token, before a session starts or a message is sent, or from **Test Connection**. If the server ends a sign-in early, the notification comes only when the token is due for renewal.
- **What it doesn't cover.** A server you never signed in to gives no notification: OpenIDEA doesn't ask servers in advance whether they need a sign-in.

🤖 Generated with [Claude Code](https://claude.com/claude-code)
