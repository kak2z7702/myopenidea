# Журнал: review-ui-project-tree-stale-reload

Worktree: `/Users/alex/GolandProjects/myopenidea/.worktrees/rv-project-tree`
Branch: `fix/review-project-tree-reload` from `upstream/main` `e47eaefab`
Commit: `bfc81b725eaebb5ebf9a50443e6266b27e892a01` (not pushed, no PR)
Main workspace was not used for product code.

## Bug on upstream/main

`load` in `src/features/project-tree/store.ts` returned the in-flight promise before looking at `force`. A forced `readDir` that arrived after the listing was snapshotted never scheduled a follow-up. Confirmed by the new test before the fix.

Before (`pnpm vitest run src/features/project-tree/store.test.ts -t "re-reads a folder that changes again"`):

```
FAIL  src/features/project-tree/store.test.ts > refresh on fsChanged > re-reads a folder that changes again while its readDir is in flight
AssertionError: expected [ 'main', 'a.txt' ] to deeply equal [ 'main', 'a.txt', 'b.txt' ]

- Expected
+ Received

  [
    "main",
    "a.txt",
-   "b.txt",
  ]

Test Files  1 failed (1)
     Tests  1 failed | 34 skipped (35)
```

## Fix

`InflightRead.started` is set only when `readDir` is called, after `withReadSlot` grants a slot. A forced caller (`load(..., true)`, including `loadDir(path, true)` from `operations.ts` and `reloadDirs`) sets `reread` only when `started` is already true. When that read settles and `generation` is unchanged, the shared promise awaits one more `load`. Forced calls during that follow-up set `reread` on the follow-up and are included in the same chain, so `reloadDirs` flushes the final listing. A request still queued in `withReadSlot` does not set `reread`. Non-forced callers still join the in-flight promise. Generation, deletion handling, root order, `READ_SLOTS`, and `pending` are unchanged.

`model.ts` (`planRefresh`), `operations.ts` (`loadDir(path, true)`), and `index.ts` (`applyFsChange`) were read and left unchanged. No locale strings. `review-ui-minor-fixes` was not edited.

## After

`pnpm vitest run src/features/project-tree`: 59 files, 815 tests passed.

## Not verified

Desktop app was not launched. The race was not reproduced in the running IDE. Full frontend suite, `pnpm typecheck`, and a large-checkout read-count measurement were not run. Exported types and `src/bindings.ts` were not changed.
