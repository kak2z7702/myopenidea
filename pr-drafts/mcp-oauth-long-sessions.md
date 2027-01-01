<!-- Goes out only after Alex's yes. Branch feat/mcp-oauth-long-sessions -->

# feat(agents): keep MCP sign-ins working in long sessions

## What and why

Before: an agent got the access token of a signed-in MCP server when its session started, and never a newer one. In a conversation that outlived the token (often an hour), the server answered 401 from then on, and its tools stopped working until the session was restarted.

After: when a token is about to expire, your next message first renews it, restarts the agent with the new one and resumes the conversation. The same happens when another session or **Test Connection** has renewed the token, because some servers end the old one then.

Agents take the headers of MCP servers only when a session opens, so a restart is the way to hand over a new token. It is the restart that a change of the MCP settings already causes.

The second part of #9191, after #15963.

## How it was verified

- New test: with the same token the agent keeps running; with a renewed one the next message loads the session again with it. An agent that can't resume, one with background work, and one whose sign-in expired with no new token are left running.
- `cargo test -p ide-agent --lib`: 1327 passed. clippy on `ide-agent` passes.
- In the desktop app on Linux, with a fake MCP server whose tokens live 80 seconds and a script as the agent, which calls the server on every message: messages at 0 and 13 seconds used one process; at 51 seconds and again after the token had expired, the token was renewed, the agent restarted and the call succeeded. All messages and answers stayed in the conversation, once each. After the server ended the sign-in, the agent kept running and the server showed **Sign-in expired**.
- Not tried: Claude Code, Codex and Copilot with a real server. From their code here, all three get the headers again when a session is resumed.

No visible change apart from the moment the restart takes.

## Review focus

- **When it happens.** A token is renewed 10 minutes before it expires, or halfway through a shorter life, as at the start of a session. With an hour-long token that is a restart every 50 minutes, and only in a conversation without 5-minute pauses: after one the agent is stopped anyway by default.
- **What it doesn't cover.** A single turn that runs past the token's end still loses the server until your next message. That would need a local proxy between the agent and the server.

🤖 Generated with [Claude Code](https://claude.com/claude-code)
