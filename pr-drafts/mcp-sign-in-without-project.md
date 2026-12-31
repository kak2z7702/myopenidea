<!-- Goes out only after Alex's yes. Branch fix/mcp-sign-in-without-project -->

# fix(agents): sign in to MCP servers with no project open

## What and why

In Settings opened from the Welcome screen, **Sign In…** on one of your own MCP servers failed with "no project is open in this window", and so did **Test Connection**. Both now work there. They asked for a trusted project, although these servers belong to you and not to a project; now they follow the rule of the agents' own sign-ins: no project open, or a trusted one.

**Sign Out** now also clears the tools that the ended sign-in listed. They stayed until the next connection test.

A follow-up to #15963 (#9191).

## How it was verified

- To reproduce on `main`: open Settings from the Welcome screen, add a global HTTP server that uses OAuth, press **Sign In…**. Seen on macOS with the MCP project's public test server.
- New test: with no project open, a global server is signed in to, tested and signed out of; with an untrusted project open, signing in and testing are refused. The server page's test checks that Sign Out clears the tools.
- `cargo test -p ide-host --test integration mcp`: 159 passed. The command snapshot, clippy on `ide-host` and the tests of the MCP settings page pass.
- In the desktop app on Linux, in Settings from the Welcome screen, with a fake MCP server: **Sign In…**, 2 tools listed, Cancel, an expired sign-in, and Sign Out clearing the tools. That was before the rebase on the current `main`, which had no conflicts.

## Review focus

**Test Connection** on a local (stdio) server now also runs its command with no project open, in your home folder. It is a command from your own global settings; a project's servers still need their trusted project and your approval.

🤖 Generated with [Claude Code](https://claude.com/claude-code)
