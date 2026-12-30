# Черновик PR: пункт 7, переподключение веб-версии

Открыт 29 декабря по слову Алекса: https://github.com/l0ng-ai/openidea/pull/14777. Текст в PR совпадает с этим. Ветка `fix/web-bridge-reconnect-early-close` в форке, один коммит 47828b7d от `upstream/main` 2b2847d3.

Первое подключение не меняли: это `review-core-minor-fixes`, пункт 2, там нужно решение мейнтейнера.

Сверх proposal: та же ошибка была и у кнопки Take Over. Если новое соединение закрывалось до `ready`, статус оставался `connecting`, и страница висела без предупреждения. Правка та же.

**Title:** `fix(web): keep reconnecting when a new connection closes early`

**Description:**

```markdown
## What and why

In the browser version (`openidea-server --web`), the page could stop reconnecting after a lost connection and show "Reconnecting…" until it was reloaded. This happened when a reconnect opened but closed again before the server's `ready` message, for example because the server was still restarting.

The bridge treated that as a failed first connection and gave up. Only a failure that also raised an `error` event was retried. Now only the first connection gives up, and any later one is retried with the same delays as before. The same applies after **Take Over**.

## How it was verified

- `src/platform/webBridge.test.ts`: two cases fail on `main` and pass here, a reconnect that closes before `ready` and the same after **Take Over**. New tests also check that a drop with both `error` and `close` starts only one attempt, and that a failed first connection still isn't retried; both pass on `main` too.
- With real sockets: a local WebSocket server that drops the first two reconnects right after the handshake, and Node's WebSocket client. On `main` the bridge stops after the first dropped reconnect and stays `reconnecting`. Here it connects on the third. The result is the same with and without a close frame.
- `pnpm vitest run src/platform src/workbench`: 2673 passed, 12 skipped. `pnpm typecheck`, `pnpm lint`, `pnpm format:check`, `pnpm knip`, `pnpm build`, `pnpm check:bundle`: pass.
- No visible change: the existing banner is shown as before.
- Not run: a real browser against a restarting `openidea-server`, the whole `pnpm test`, and `e2e` (no spec covers the browser version).

🤖 Generated with [Claude Code](https://claude.com/claude-code)
```
