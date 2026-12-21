# Agent log: review-feat-b-cucumber-rescan-on-save

## 2026-12-19

- Created worktree `.worktrees/rv-cucumber-rescan` on branch `fix/review-cucumber-rescan` from `upstream/main` (`08cd76e6a`).
- Read `proposal.md` including Решение, and `AGENTS.md`.
- Confirmed the bug is still present on `upstream/main`:
  - `src/features/cucumber/index.ts` `fsChanged` handler calls `clearStepIndex()` whenever any created/modified/removed path matches `isCucumberSource`.
  - `isCucumberSource` matches any `.feature` or script extension (`.js/.ts/.java/.kt/.py` and variants), whether or not the file defines steps.
  - Saving a `.feature` or step file already rescans (expected). Saving an unrelated `.ts` also rescans (the bug). Continuing with the decided fix.
- Решение: targeted backend check of changed scripts; full scan only when steps could have changed; account for first definition, deletion, rename, exclusions, project switch; no full incremental index; keep `trusted` and `spawn_blocking`; regenerate `src/bindings.ts` and `src-tauri/tests/commands.snap`.
- Added `src/features/cucumber/index.test.ts`. Before the fix (`pnpm vitest run src/features/cucumber/index.test.ts`):

```
 ❯ src/features/cucumber/index.test.ts (2 tests | 1 failed) 2149ms
   ❯ cucumber undefined steps on save (2)
     × does not rescan every Cucumber source when an unrelated script is saved 1951ms

 FAIL  src/features/cucumber/index.test.ts > cucumber undefined steps on save > does not rescan every Cucumber source when an unrelated script is saved
AssertionError: expected 2 to be 1 // Object.is equality

- Expected
+ Received

- 1
+ 2

 ❯ src/features/cucumber/index.test.ts:150:42
    148|     await flushRecheck();
    149|
    150|     expect(hoisted.cucumberSourcesCalls).toBe(1);

 Test Files  1 failed (1)
      Tests  1 failed | 1 passed (2)
```

The step-file diagnostics test passed before the fix.

- Implemented the Решение in the worktree:
  - Backend `cucumber_sources_for(paths)` reads only the named files, keeps `trusted` + `spawn_blocking`, and applies the same excludes (`node_modules`, `site-packages`) and size limits.
  - UI rescans only when a `.feature` changes, an indexed source is written or removed, or a previously unknown script now contains a step call. Project switch clears the index.
  - Regenerated `src/bindings.ts` and `src-tauri/tests/commands.snap`.
- After the fix:
  - `cargo test -p ide-host --lib ops::bdd`: 2 passed
  - `pnpm vitest run src/features/cucumber/index.test.ts`: 3 passed
  - `pnpm typecheck`: passed
  - `cargo fmt --all`: done
  - `cargo clippy -p ide-host -p openidea --all-targets -- -D warnings`: passed
  - `cargo clippy -p openidea --all-targets -- -D warnings`: passed
- Committed `5c175e260` on `fix/review-cucumber-rescan`. Not pushed. No PR. Agent log not committed.
