<!-- Merged as #15963 -->

# feat(agents): sign in to remote MCP servers with OAuth

## What and why

A remote MCP server that uses OAuth now has **Sign In…** on its page in Settings > Agents > MCP > External Servers. It opens the sign-in page in the web browser, and new sessions get the server with the access token. Until now such a server only answered `HTTP 401`, unless you copied a token into an `Authorization` header by hand.

The sign-in is kept in the OS credential store, never in settings files, and is refreshed before a session starts. **Sign Out** and deleting the server forget it and revoke it.

This is the first step of #9191, so the issue stays open. Not here yet: a sign-in offered from the chat, servers that need a client id registered by hand, and a new token for a session that is already running.

## How it was verified

- New tests: the browser callback, PKCE and token requests in `ide-http`; the whole sign-in against a fake server in `ide-host` (discovery, registration, refresh, an expired sign-in, answers of another server, addresses that are not `https`); a session that waits for the refresh in `ide-agent`; the server page in vitest.
- `cargo test`: `ide-http` 222 passed, `ide-agent` 1303 passed, `ide-host --lib` 1632 passed and 7 failed, `ide-host --test integration mcp` 156 passed and 1 failed. The 7 are my sandbox: its `git` doesn't run a repository's filters (5 `mcp::vcs` tests), and 2 `java_file` tests pass without its `JAVA_TOOL_OPTIONS` and with a UTF-8 locale. The 1 is `a_run_is_seen_only_in_its_trusted_project`, which passes and fails by turns here on the order of two runs started at once; this change doesn't touch that code.
- vitest for agents, settings and platform: 5679 passed. `cargo clippy --all-targets -- -D warnings` for the four crates, `cargo fmt`, `typecheck`, `lint`, `format:check` and `knip`: clean. `src/bindings.ts` is regenerated.
- In the desktop app on Linux with a fake MCP server and its authorization server on the same machine, in the Settings window and in the dialog: sign in, tools listed, Cancel, a refusal in the browser, a token refreshed before a new session, the `Authorization` header in what the agent got, an expired sign-in, the sign-in kept after a restart, and Sign Out and Delete revoking it. No token in the settings files. After this check I only rebased and tidied how the open listeners are stored.
- Not tried: a real service, macOS and Windows, the OS keychain (this machine has none, so the values went to the local file OpenIDEA falls back to) and a remote host.

| Before                                                                                                                                        | After: the server asks for a sign-in                                                                                              | Signed in                                                                                                                                 |
| --------------------------------------------------------------------------------------------------------------------------------------------- | --------------------------------------------------------------------------------------------------------------------------------- | ----------------------------------------------------------------------------------------------------------------------------------------- |
| ![HTTP 401 and no way to sign in](https://raw.githubusercontent.com/kak2z7702/myopenidea/16e1128fa7b07d61937fbe6b58ef0173ea689119/before.png) | ![Sign-in required](https://raw.githubusercontent.com/kak2z7702/myopenidea/16e1128fa7b07d61937fbe6b58ef0173ea689119/required.png) | ![Signed in, tools listed](https://raw.githubusercontent.com/kak2z7702/myopenidea/16e1128fa7b07d61937fbe6b58ef0173ea689119/signed-in.png) |

| Waiting for the browser                                                                                                                 | Expired                                                                                                                         | Dark                                                                                                                                   |
| --------------------------------------------------------------------------------------------------------------------------------------- | ------------------------------------------------------------------------------------------------------------------------------- | -------------------------------------------------------------------------------------------------------------------------------------- |
| ![Waiting for the browser](https://raw.githubusercontent.com/kak2z7702/myopenidea/16e1128fa7b07d61937fbe6b58ef0173ea689119/waiting.png) | ![Sign-in expired](https://raw.githubusercontent.com/kak2z7702/myopenidea/16e1128fa7b07d61937fbe6b58ef0173ea689119/expired.png) | ![Signed in, dark](https://raw.githubusercontent.com/kak2z7702/myopenidea/16e1128fa7b07d61937fbe6b58ef0173ea689119/signed-in-dark.png) |

## Review focus

- **The agent gets the access token** as a header, as it gets the headers of a configured server today. The refresh token never leaves the host. A session that outlives its access token has to be started again.
- **Where credentials may go.** Only to `https` addresses, or to this computer when the MCP server itself runs here. The token is bound to the URL you signed in at: change the URL, and it isn't sent.
- **The browser comes back to your computer**, also in remote development, while the token exchange and the tokens stay on the project's host.
- **`ide_http::oauth`** has the token request, PKCE and the callback listener on their own, so that the HTTP client's OAuth (#15938) can share them. Whichever merges second should switch to it; I'll do that.

🤖 Generated with [Claude Code](https://claude.com/claude-code)
