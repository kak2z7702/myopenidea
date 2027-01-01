# Черновик PR: OAuth 2.0 в HTTP-клиенте, вход в браузере

Принят 1 января: https://github.com/l0ng-ai/openidea/pull/16080. Ветка `feat/http-client-oauth2-browser` в форке. Спека: `openspec/changes/http-client-oauth2`, это PR 2 из 4.

**Title:** `feat(http-client): sign in in the browser for OAuth 2.0 tokens`

**Description:**

````markdown
Closes #13378

## What and why

`{{$auth.token("my-api")}}` now works with the `Authorization Code` grant. The first request opens the server's sign-in page in your browser, waits for you to come back, and is then sent with the token. When the token expires, OpenIDEA refreshes it without asking. Until now such a request failed with `the "Authorization Code" grant type is not supported`.

`{{$auth.idToken("my-api")}}` and `"Use ID Token": true` work too. With #15938, this covers everything the issue asks for.

It uses the browser listener of #15963. The window's part of it moved to `src/platform/browserSignIn.ts`, so MCP servers and the HTTP client share it.

## How it was verified

| Waiting, light | Waiting, dark | The answer after the sign-in |
| --- | --- | --- |
| ![Waiting for the sign-in, light theme](https://raw.githubusercontent.com/kak2z7702/myopenidea/8a5d5983287653188c5c66cc57f16803b1874074/waiting-light.png) | ![Waiting for the sign-in, dark theme](https://raw.githubusercontent.com/kak2z7702/myopenidea/8a5d5983287653188c5c66cc57f16803b1874074/waiting-dark.png) | ![The answer of the API](https://raw.githubusercontent.com/kak2z7702/myopenidea/8a5d5983287653188c5c66cc57f16803b1874074/answer-light.png) |

- In the desktop app on Linux, with a real server (`oidc-provider` 9.16) and an API that checks the token: the request waits, **Open Page Again** opens the same page, **Stop Request** closes the port, and after the sign-in the API answers 200. A script played the browser: it followed the page's redirects and filled in the server's forms.
- With the same server, outside the app: clients with and without a secret, a fixed `Redirect URL`, a refresh after a 4-second token expired, and a sign-in the server refused.
- New tests in `crates/ide-http/tests/auth.rs`: PKCE, the redirect address, a refused or stopped sign-in, refresh, a token the API refuses, ID tokens. In `ide-host`: the window's answer, and an agent's request that needs a sign-in sends nothing. In `store.test.ts`: the browser, a taken port, a web window and Stop.
- `cargo test -p ide-http`: 403 passed. `cargo test -p ide-host --test integration -- mcp:: rpc::`: 157 passed. `cargo test -p ide-host --lib`: 1638 passed, 5 failed. Those are the `mcp::vcs` tests that also failed in my sandbox for #15938: its `git` is wrapped so that it doesn't run a repository's filters.
- `pnpm vitest run` on the HTTP client, agents and locales: 3479 passed.
- `cargo clippy -p ide-http -p ide-host -p openidea --all-targets -- -D warnings`, `cargo fmt --all --check`, `tsc`, `oxlint`, `knip`: clean. `src/bindings.ts` is regenerated.
- Not tried: macOS, Windows, a person in a real browser, and a project on a remote host.

## Review focus

- **PKCE is on unless the file says `"PKCE": false`.** As far as I can tell from the docs, JetBrains turns it on only when asked. RFC 8252 requires it for desktop apps.
- **`Redirect URL` has to be an `http` address of this computer.** The JetBrains client has its own browser window and can catch any address; your own browser can't. Other addresses give an error before anything opens.
- **`401` from the API.** The next run refreshes the token. If the new one is refused too, the run after that signs in again, so access you were given back doesn't need a restart.

🤖 Generated with [Claude Code](https://claude.com/claude-code)
````
