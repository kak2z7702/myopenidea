# Agent log — review-plat-bad-when-clause-throws

**Worktree:** `/Users/alex/GolandProjects/myopenidea/.worktrees/rv-when-clause`  
**Branch:** `fix/review-bad-when-clause`  
**Base:** `upstream/main` @ `4f615490b`

## Bug confirmed

`compileWhen` in `src/platform/context.ts` threw on malformed expressions (`tokenize` / parser errors) and only called `cache.set` on success. `evaluateWhen` and `isActionEnabled` had no try/catch, so one bad plugin `when` could abort keybinding dispatch for every action checked after it.

## Fix

- Wrapped parse/tokenize in `try/catch` inside `compileWhen`.
- On failure: `logError(\`invalid when clause: ${expr}\`, reason)`once, cache`() => false`, return it.
- Grammar unchanged; empty/whitespace clauses still compile to always-true.

## Tests

Replaced `rejects malformed clauses` (expected throw) with:

1. Malformed clause returns `false`, does not throw, later valid clause still evaluates.
2. Repeated `compileWhen` on the same bad expression logs once (cache hit).

## Verification

```text
pnpm vitest run src/platform/context.test.ts
# 15 passed

pnpm typecheck
# ok
```

## Files changed

- `src/platform/context.ts`
- `src/platform/context.test.ts`

## Out of scope (per proposal)

- Plugin manifest validation at registration time.
- Keymap dispatcher integration test (proposal lists it; unit tests cover the root cause).
