# Plugin navigation (item 3)

Worktree: `.worktrees/rv-plugin-nav` on branch `fix/review-plugin-nav-poll` (from `upstream/main` @ c79491561).

## Bug confirmed on upstream/main

`runDiscovery` finally always scheduled `setTimeout(() => void discover(), 1000)` when `!discovered`, including while `inventory.indexing` was true. During a 5 s wait this produced 6 `pluginNavigationFiles` calls instead of 1. An `indexState(false)` during an in-flight request was coalesced into the active promise and never triggered a follow-up pass.

## Changes (scope: `navigation.ts`, `navigation.test.ts` only)

- Retry only on `discoveryFailed`, with exponential backoff (1 s → 60 s cap).
- Store retry timer in `discoveryTimer`; clear in `reset()` via `clearDiscoveryRetry()`.
- While indexing, rely on `indexState`; no 1 s poll.
- Remember `indexState(false)` during an active discovery promise (`pendingIndexComplete`); run a final pass when the promise completes.

## Tests

### Before fix

```
pnpm vitest run src/features/plugins/navigation.test.ts -t "discovery retry while indexing"

 FAIL  does not schedule a 1s retry while inventory.indexing is true
       expected 1 times, but got 6 times

 FAIL  clears a pending discovery retry in reset
       expected 3 times, but got 6 times

 FAIL  runs discovery after indexState(false) that arrived during an in-flight request
       expected 2 times, but got 1 times
```

Full file before fix: 2 failed | 24 passed (26).

### After fix

```
pnpm vitest run src/features/plugins/navigation.test.ts

 Test Files  1 passed (1)
      Tests  26 passed (26)
```

## Other minor-fix items

Not touched: GraphQL, Plots, Python Packages, cross-feature imports, locales, ansi.
