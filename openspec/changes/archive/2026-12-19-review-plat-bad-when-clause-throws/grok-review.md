# Grok review — review-plat-bad-when-clause-throws

**Verdict:** APPROVE  
**Worktree:** `/Users/alex/GolandProjects/myopenidea/.worktrees/rv-when-clause`  
**Branch:** `fix/review-bad-when-clause`  
**Commit reviewed:** `7698b762ee45925da898c715311ac6ee56daf79e`  
**Base:** merge-base with `upstream/main` is `4f615490b6759a7200b219977a2e7d33154746f9`  
**Reviewer commits:** none  
**PR / push:** not done

The branch is ready for a PR.

## Diff against upstream/main

One commit, two files:

- `src/platform/context.ts`
- `src/platform/context.test.ts`

`compileWhen` now wraps tokenize/parse in `try/catch`. On failure it calls `logError(\`invalid when clause: ${expr}\`, reason)`, caches `() => false`, and returns that predicate. Later `compileWhen`/`evaluateWhen` hits the cache and does not throw.

Empty and whitespace-only clauses still return always-true before the cache lookup. Successful parses still cache the compiled predicate.

## Grammar and rewrite

`git diff -w 4f615490b HEAD -- src/platform/context.ts` shows only:

- `import { logError } from "./errorLog"`
- `try {` / `catch` around the existing parser
- the failure path above

The tokenizer, `parseOr` / `parseAnd` / `parseUnary`, comparison literals, and trailing-token check are unchanged. The large line count in the raw diff is re-indentation from the `try` block. No unrelated refactor.

## Behaviour checks

| Requirement                | Result                                                                                             |
| -------------------------- | -------------------------------------------------------------------------------------------------- |
| Bad clause does not throw  | `evaluateWhen("pluginTypo &&", ctx)`                                                               |
| Bad clause returns `false` | same test                                                                                          |
| Logs once                  | first test: two evaluations, `logError` once; cache test: two `compileWhen` calls, `logError` once |
| Failure is cached          | second parse would log again; log count stays 1                                                    |
| Valid clauses still work   | existing `it.each` table, plus `evaluateWhen("editorFocus", ctx) === true` after a bad clause      |
| Grammar unchanged          | whitespace-insensitive diff                                                                        |

`isActionEnabled` still calls `evaluateWhen` with no local `try/catch`. After this change that call returns `false` for a malformed `when`, so the keydown loop in `keymap.ts` can continue to later actions.

## Regression tests vs old code

New tests on `4f615490b` `context.ts` (parser restored, tests kept):

```text
Tests  2 failed | 13 passed (15)

treats malformed clauses as false without breaking later evaluations
  expected [Function] to not throw ... 'Error: expected key in when clause: pluginTypo &&'

caches malformed clauses so compileWhen does not re-parse
  Error: expected key in when clause: anotherTypo &&
```

Same tests on the fix: 15 passed.

The old suite expected `evaluateWhen("a &&")` and `evaluateWhen("(a")` to throw. That expectation is replaced, which matches the proposal.

## Out of scope (accepted)

The proposal also listed a dispatcher test (two actions on one key). This change does not add it. The unit tests cover the throw/cache root cause; `isActionEnabled` is a thin wrapper around `evaluateWhen`. Plugin-manifest validation at registration stays out of scope, as in the proposal.

## Checks on the fix (after restoring the worktree)

```text
pnpm vitest run src/platform/context.test.ts
# Test Files  1 passed (1)
# Tests  15 passed (15)

pnpm typecheck
# tsrs --noEmit && ...  (exit 0)
```

Working tree clean at `7698b762e`.
