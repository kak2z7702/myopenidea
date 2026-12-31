# Черновик PR: вход в удалённые MCP-серверы через OAuth

Открыт 31 декабря: https://github.com/l0ng-ai/openidea/pull/15963. Ветка `feat/mcp-oauth-sign-in` в форке. Ниже текст с правкой для окна без проекта (ветка `fix/mcp-sign-in-without-project`): в PR он попадёт после «да» от Алекса. Спека: `openspec/changes/mcp-oauth-sign-in`, это PR 1 из 4.

**Title:** `feat(agent): sign in to remote MCP servers with OAuth`

**Description:**

```markdown
## What and why

A remote MCP server that uses OAuth now has **Sign In…** on its page in Settings > Agents > MCP > External Servers. It opens the sign-in page in the web browser, and new sessions get the server with the access token. Until now such a server only answered `HTTP 401`, unless you copied a token into an `Authorization` header by hand.

The sign-in is kept in the OS credential store, never in settings files, and is refreshed before a session starts. **Sign Out** and deleting the server forget it and revoke it.

This is the first step of #9191, so the issue stays open. Not here yet: a sign-in offered from the chat, servers that need a client id registered by hand, and a new token for a session that is already running.

## How it was verified

- New tests: the browser callback, PKCE and token requests in `ide-http`; the whole sign-in against a fake server in `ide-host` (discovery, registration, refresh, an expired sign-in, answers of another server, addresses that are not `https`); a session that waits for the refresh in `ide-agent`; the server page in vitest.
- `cargo test`: `ide-http` 222 passed, `ide-agent` 1303 passed, `ide-host --lib` 1632 passed and 7 failed, `ide-host --test integration mcp` 158 passed. The 7 are my sandbox: its `git` doesn't run a repository's filters (5 `mcp::vcs` tests), and 2 `java_file` tests pass without its `JAVA_TOOL_OPTIONS` and with a UTF-8 locale.
- vitest for agents, settings and platform: 5679 passed. `cargo clippy --all-targets -- -D warnings` for the four crates, `cargo fmt`, `typecheck`, `lint`, `format:check` and `knip`: clean. `src/bindings.ts` is regenerated.
- In the desktop app on Linux with a fake MCP server and its authorization server on the same machine, in the Settings window and in the dialog: sign in, tools listed, Cancel, a refusal in the browser, a token refreshed before a new session, the `Authorization` header in what the agent got, an expired sign-in, the sign-in kept after a restart, and Sign Out and Delete revoking it. No token in the settings files. With no project open, in Settings from the Welcome screen: sign in, tools listed, Cancel, an expired sign-in and Sign Out.
- On macOS, before the last commit, with the MCP project's public test server (`example-server.modelcontextprotocol.io`) and its page in a headless browser: sign in, 9 tools listed, the entry in the Keychain, the sign-in kept after a restart, and Sign Out removing the entry.
- Not tried: a commercial service, Windows, a remote host, and on macOS a refresh, a revocation and an agent that uses the server.

| Before | After: the server asks for a sign-in | Signed in |
| --- | --- | --- |
| ![HTTP 401 and no way to sign in](https://raw.githubusercontent.com/kak2z7702/myopenidea/16e1128fa7b07d61937fbe6b58ef0173ea689119/before.png) | ![Sign-in required](https://raw.githubusercontent.com/kak2z7702/myopenidea/16e1128fa7b07d61937fbe6b58ef0173ea689119/required.png) | ![Signed in, tools listed](https://raw.githubusercontent.com/kak2z7702/myopenidea/16e1128fa7b07d61937fbe6b58ef0173ea689119/signed-in.png) |

| Waiting for the browser | Expired | Dark |
| --- | --- | --- |
| ![Waiting for the browser](https://raw.githubusercontent.com/kak2z7702/myopenidea/16e1128fa7b07d61937fbe6b58ef0173ea689119/waiting.png) | ![Sign-in expired](https://raw.githubusercontent.com/kak2z7702/myopenidea/16e1128fa7b07d61937fbe6b58ef0173ea689119/expired.png) | ![Signed in, dark](https://raw.githubusercontent.com/kak2z7702/myopenidea/16e1128fa7b07d61937fbe6b58ef0173ea689119/signed-in-dark.png) |

## Review focus

- **The agent gets the access token** as a header, as it gets the headers of a configured server today. The refresh token never leaves the host. A session that outlives its access token has to be started again.
- **Where credentials may go.** Only to `https` addresses, or to this computer when the MCP server itself runs here. The token is bound to the URL you signed in at: change the URL, and it isn't sent.
- **Where signing in is allowed.** In a trusted project, or with no project open, like the agents' own sign-ins. **Test Connection** follows the same rule now, because it runs right after a sign-in. A project's own server still needs its trusted project and your approval.
- **The browser comes back to your computer**, also in remote development, while the token exchange and the tokens stay on the project's host.
- **`ide_http::oauth`** has the token request, PKCE and the callback listener on their own, so that the HTTP client's OAuth can share them. #15938 is merged with a token request of its own; I'll switch it to this one in a follow-up.

🤖 Generated with [Claude Code](https://claude.com/claude-code)
```
