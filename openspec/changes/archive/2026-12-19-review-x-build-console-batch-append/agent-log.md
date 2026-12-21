# Agent log — review-x-build-console-batch-append

## Initial check

- Branch/worktree created: `fix/review-build-console-batch` at `.worktrees/rv-build-console`
- upstream/main `store.ts` lines 433-446 and 559-567: both `flush` loops call `applyBuildEvent` per event → bug confirmed (not already fixed)

## Vitest — `build store batch flush` (before fix)

Simulated pre-fix by making `applyBuildEvents` loop `applyBuildEvent` per event (same as old flush).

```
FAIL matches per-event state and appends console output once per batch
AssertionError: expected "appendConsoleLines" to be called 1 times, but got 8 times
1 failed | 1 passed (filter test still passes per-event)
```

## Vitest — after fix

```
pnpm vitest run src/features/build/build.test.tsx -t "build store batch flush"
2 passed | 48 skipped

pnpm vitest run src/features/build/build.test.tsx
50 passed
```

## Typecheck

`pnpm typecheck` — passed after adding `fraction: null` on test progress events.

## Not verified

- Desktop app / Tauri MCP
- `pnpm perf` with large build log
- vitest bench (explicitly out of scope per task)
