# Черновик PR: OAuth 2.0 в HTTP-клиенте, Client Credentials

Открыт 31 декабря: https://github.com/l0ng-ai/openidea/pull/15938. Ветка `feat/http-client-oauth2` в форке. Спека: `openspec/changes/http-client-oauth2`, это PR 1 из 4.

**Title:** `feat(http-client): get OAuth 2.0 tokens for {{$auth.token("…")}}`

**Description:**

````markdown
## What and why

A `.http` request can now use `{{$auth.token("my-api")}}`. OpenIDEA gets the access token as `Security` > `Auth` of the environment describes, keeps it in memory, and gets a new one when it expires. Until now the placeholder was an unresolved variable, so files written for the JetBrains HTTP Client couldn't be sent.

This is the first step of the second half of #13378 and covers its example, the `Client Credentials` grant. Signing in with the browser (`Authorization Code`) comes next, so the issue stays open. Other grant types say that they are not supported, and the request isn't sent.

## How it was verified

- New tests in `crates/ide-http/tests/auth.rs`: where the id and secret go, custom parameters, a token in the URL, headers, `Basic` and the body, expiry, two requests at once, Stop, and errors without the secret.
- New tests in `ide-host`: a second run reuses the token, and a run after a `401` gets a new one. When an agent runs the request, nothing is sent before you approve getting the token.
- `cargo test -p ide-http`: 389 passed. `cargo test -p ide-host --test integration mcp::`: 147 passed.
- `cargo test -p ide-host --lib`: 1605 passed, 7 failed. They are my sandbox, not this change: 5 `mcp::vcs` tests need a `git` that runs a repository's filters, and mine is wrapped so that it doesn't. 2 `java_file` tests pass without the sandbox's `JAVA_TOOL_OPTIONS` and with a UTF-8 locale.
- `cargo clippy -p ide-http -p ide-host --all-targets -- -D warnings`, `cargo fmt --all --check` and `oxfmt --check` on the four guide pages: clean.
- With a real server (`oidc-provider` 9.16) and an API that checks the token: the header and the body variants, a secret with special characters, a wrong secret, and a new token after a 4-second one expired.
- Not tried: the desktop app window, macOS and Windows.

No visible change. The guide has a new "OAuth 2.0" section in English and Chinese.

## Review focus

- **Merging the two files.** Each field is looked up like a variable: private file, public file, then `$shared`. So `Client Secret` can stay in the private file. The JetBrains docs don't say how they merge.
- **`401` from the API.** The token is dropped, but the request isn't sent again, because repeating a `POST` could do harm.
- **Convert to cURL and Copy** uses a token from an earlier run and never asks the server for one.

🤖 Generated with [Claude Code](https://claude.com/claude-code)
````
