# review-feat-b-graphql-discovery-retry-loop

Worktree: `/Users/alex/GolandProjects/myopenidea/.worktrees/rv-graphql-discovery`
Branch: `fix/review-graphql-discovery` (from `upstream/main` at `bd7179f5d`)
Commit: `760a85680` — not pushed, no PR.

OpenSpec apply was blocked (design and tasks are not written; specs are skipped). The request already fixed the behavior, so the code change follows that decision and the proposal. No design or tasks file was added.

## Confirmed on upstream/main

There was no shared discovery promise.

- `discoverSchemasNow` always bumped `generation` and started four `findFiles` calls.
- `ensureDiscovered` started another search whenever `projects` was null, including while one was already running. The first search then failed the generation check and its caller could show "No GraphQL endpoint".
- `resetGraphQL` restored the initial store but left `generation` alone, so a search for project A could still publish after A → B → A.
- `finally` set `discovering: false` while `projects` stayed null, and the toolbar and Schemas view effects called `discoverSchemasNow` again. A cancellation skipped the notification and still looped.
- The failure notification had no `key`, so repeats stacked.
- `index.ts` returned early while `projects` was null, so a schema or config change after the first error did not search again.

## Behavior

One discovery state for the open project: `idle`, `running`, `error`. One promise.

- A second `ensureDiscovered` waits for that promise.
- Explicit restart (`discoverSchemasNow(true)`) and a relevant file change after an error start another search. Nothing schedules an automatic retry.
- Cancellation sets `error` and does not notify, so the effects do not start another search.
- `resetGraphQL` bumps the generation and drops the promise. A result is published only when the generation and the project root still match, so a stale `catch` / `finally` cannot notify, publish, or clear a newer search.
- The failure notification uses `key: "graphql-discovery"`.
- `runQuery` and `introspectEndpoint` are unchanged. `introspectEndpoint` still calls `discoverSchemasNow()` with no force flag.

## Tests before the fix

`pnpm vitest run src/features/graphql/discovery.test.tsx` — 6 failed.

- second `ensureDiscovered` while a search is pending: expected `{ calls: 4, noEndpoint: 0 }`, got `{ calls: 8, noEndpoint: 1 }`
- reset during a search, project A then B then A: expected `projects` null, got the default schema for `/a`
- failure after reset: expected no notification, got one with `key: undefined`
- failure or cancellation while the GraphQL view is mounted: expected 4 `findFiles` calls, got 8
- schema file change after an error: expected 8 `findFiles` calls, got 4
- a second explicit search after a failure: expected 1 notification, got 2

## Tests after the fix

- `pnpm vitest run src/features/graphql` — 3 files, 39 tests passed
- `pnpm vitest run src/platform/locales/textCatalog.test.ts src/platform/i18n.test.ts` — 83 passed, 9 skipped
- `pnpm typecheck` — passed

`GraphQL schema discovery failed` was already in `zh.json` (`GraphQL 架构发现失败`). It was added to `en.json`.

## Files

- `src/features/graphql/store.ts`
- `src/features/graphql/index.ts`
- `src/features/graphql/editor.tsx`
- `src/features/graphql/GraphQLView.tsx`
- `src/features/graphql/discovery.test.tsx`
- `src/platform/locales/text/en.json`

`git diff` of `store.ts` has no hunks in `runQuery`, `introspectEndpoint`, `send`, or `httpExecute`.
