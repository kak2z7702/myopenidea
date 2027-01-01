# refactor(http-client): share the token request with the MCP sign-in

Открыт 1 января: https://github.com/l0ng-ai/openidea/pull/16108. Ветка `refactor/http-client-oauth2-token-request`.

## What and why

The HTTP client and the MCP sign-in now ask a token endpoint with the same code, `ide_http::oauth::request_tokens`. I promised this in #15963: the HTTP client had its own copy of the request, because #15938 and #15963 were written at the same time.

No visible change, apart from three rare error messages:

- **HTTP client:** the one for a response over 1 MiB is worded differently.
- **MCP sign-in:** when the server redirects the token request, it says that redirects are not followed, instead of "the server refused the token request".
- **MCP sign-in:** a very long error code from the server is shortened, as its description already was.

## How it was verified

- `cargo test -p ide-http`: 410 passed. The HTTP client's tests in `crates/ide-http/tests/auth.rs` are unchanged.
- `cargo test -p ide-host --lib -- mcp_oauth http`: 39 passed. `cargo test -p ide-host --test integration -- mcp:: rpc::`: 157 passed.
- The HTTP client with a real server (`oidc-provider`), outside the app: Client Credentials in the header and in the body, a wrong secret, a browser sign-in with and without a secret, and a refresh. A script played the browser.
- `cargo clippy -p ide-http -p ide-host --all-targets -- -D warnings` and `cargo fmt --all --check`: clean.
- Not tried: an MCP sign-in with a real server after this change. Its tests use a local one.

## Review focus

- `request_tokens` takes extra headers, for `Custom Request Headers`. They replace the usual ones of the same name, `Authorization` too, as before. MCP passes none.
- `TokenError` has a new field, `refused`: the server said no, and not with a 5xx. The HTTP client uses it to ask for a new sign-in when a refresh fails. MCP still goes by the error code.

🤖 Generated with [Claude Code](https://claude.com/claude-code)
