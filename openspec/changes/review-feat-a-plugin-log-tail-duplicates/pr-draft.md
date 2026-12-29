# Черновик PR

Открыт 29 декабря по слову Алекса: https://github.com/l0ng-ai/openidea/pull/14770. Текст в PR совпадает с этим. Ветка `fix/plugin-log-tail-once` в форке, один коммит d327fb16 от `upstream/main` 2b2847d3.

**Title:** `fix(run): show a plugin's log once when reading it is slow`

**Description:**

```markdown
## What and why

A plugin's log tab in the Run tool window could show the same lines twice. The tab reads the file every 1.2 s and did not wait for the previous read. If a read took longer than that, for example in a remote project on a slow connection, the next one started from the same offset and added the same text again.

A read now starts only when the previous one is done, as the Tomcat log tabs already do.

## How it was verified

- New `src/features/run/pluginLogTail.test.tsx`, with the real Run panel and a log read that takes 2 s. `shows each line once when a read takes longer than the poll interval` fails on `main` (each line appears twice) and passes here. The other two pass on both: the last lines are still read when the run ends during a slow read, and a truncated file still starts over.
- `pnpm vitest run src/features/run src/workbench`: 3921 passed. `pnpm typecheck`, `pnpm lint`, `pnpm format:check`, `pnpm knip`, `pnpm build`, `pnpm check:bundle`: pass.
- No visible change when reads are fast.
- Not run: the running app with a real plugin and a slow host, the whole `pnpm test`, and `e2e` (no spec covers these tabs). The problem was found by reading the code and reproduced only in the test.

🤖 Generated with [Claude Code](https://claude.com/claude-code)
```
