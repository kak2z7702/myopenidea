# review-feat-b-python-console-output-cost

Status: implemented. Not pushed. No PR.

Worktree: `/Users/alex/GolandProjects/myopenidea/.worktrees/rv-python-console`
Branch: `fix/review-python-console-output`
Base at creation: `e47eaefab` (`upstream/main` as fetched then)
Commit: `dda6cff1e13ff235dadd8c49715b487880216a93`

```
fix(python-console): publish output once per frame

Every chunk updated the store and re-rendered the whole console, so a busy stream flooded the UI thread.
```

After the worktree was created, `upstream/main` moved 5 commits. None touch `src/features/python-console` or `src/ui/ansi.ts`. The branch was not rebased.

## Confirmed on that base

Chunks were not queued or published once per frame.

- `channel.onmessage` called `append` for every stdout and stderr chunk (`store.ts`).
- `append` called `useConsole.setState` for every non-empty span list.
- `appendSpans` copies the span array and merges same-style spans with `prev.text + span.text` (`src/ui/ansi.ts`). One plain span stays an array of length one. `ansi.ts` was not edited.
- `tail` keeps the last `MAX_CHARS` (1_000_000) by `.length`, which is UTF-16 code units.
- `ConsoleView` subscribed with `useConsole()` and no selector, so every store update re-rendered the whole view.

Quadratic string copy and a full DOM relayout per chunk were not treated as proven.

## Fix

- Pending spans are merged with the existing `appendSpans` / `tail` and published in one `setState` on the next `requestAnimationFrame`.
- The pending buffer is trimmed to `MAX_CHARS` UTF-16 units on each append, so a paused animation frame cannot retain the whole stream. Published output is tailed again on flush, which keeps the same tail as publishing every chunk.
- No blocking. The host pushes `OutputChunk`s into `channel.onmessage`; there is no read side to pause, and the trimmed buffer is already capped at the tail.
- Clear, restart, and project switch drop the pending buffer so a later frame cannot republish it. Stop leaves the buffer so the last frame still paints. Exit text is still appended and shows on the next frame.
- `ConsoleOutput` subscribes only to `output` and is memoized with no props. Status, header, variables, and the input stay on `ConsoleView`.

Not done: virtualization, `src/ui/ansi.ts`, `src/features/build`, locale strings.

## Tests

Before the fix, `pnpm vitest run src/features/python-console/store.test.ts`:

```
× batched output > publishes N stdout chunks from one frame in a single setState
AssertionError: expected [ …(8) ] to have a length of +0 but got 8

Test Files  1 failed (1)
     Tests  1 failed | 11 passed (12)
```

Eight stdout chunks in one turn called `setState` eight times. Order, exact tail, Clear, restart, and project switch passed on the old synchronous publish.

After the fix, `pnpm vitest run src/features/python-console`:

```
Test Files  6 passed (6)
     Tests  34 passed | 3 skipped (37)
```

Skipped: IPython and Django driver tests (no `OPENIDEA_TEST_IPYTHON` / `OPENIDEA_TEST_DJANGO`). The setState test passes (one `setState` for 8 chunks). Also covered: stdout/stderr/echo order, the exact 1_000_000-unit tail, Clear, restart, project switch, and a paused frame that receives 2_500_000 new units while the published output stays put and `bufferedOutputUnits()` stays 1_000_000.

A type-only adjustment to that test helper was re-run with `store.test.ts`, `ConsoleView.test.tsx`, and `clearConsole.test.ts`: 22 passed. `pnpm typecheck` passed after that.

`ConsoleView` test: changing status and variables does not call `spanStyle` again; the variables list still updates.

## Not verified

- `pnpm perf` was not run.
- The desktop app was not launched.
- No browser or Tauri UI pass. Scroll-follow and theme appearance were not exercised in the running app.
