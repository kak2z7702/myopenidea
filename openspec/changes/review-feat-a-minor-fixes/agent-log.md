# Database: ElapsedWidget leaks a 100 ms interval when CodeMirror reuses its DOM for an equal widget

## upstream/main check

`ElapsedWidget.destroy()` on upstream/main cleared `this.timer` on the widget instance only (`executionMarks.ts:179-181`). It did not take the DOM node and did not look up an interval by DOM, so destroying a later equal instance after CodeMirror reused the DOM left the first interval running. Not already fixed.

## Worktree

- Path: `/Users/alex/GolandProjects/myopenidea/.worktrees/rv-sql-timer`
- Branch: `fix/review-sql-elapsed-timer` from `upstream/main`

## Change

- `WeakMap<HTMLElement, ReturnType<typeof setInterval>>` stores the interval in `toDOM`, clears it in `destroy(dom)`.
- Exported `ElapsedWidget` for unit tests.
- Added `src/features/database/executionMarks.test.ts`.

## Tests (`pnpm vitest run src/features/database/executionMarks.test.ts`)

### Before fix

```
 ❯ src/features/database/executionMarks.test.ts (2 tests | 2 failed)
   × clears the interval when destroy runs on a later equal widget instance
     AssertionError: expected 1 to be +0 // Object.is equality
   × leaves no interval after document edits during execution and then end
     AssertionError: expected 2 to be 1 // Object.is equality
```

### After fix

```
 Test Files  1 passed (1)
      Tests  2 passed (2)
```

## Scope

Only the SQL elapsed-timer item. Did not touch accessibility (`ResultsView.tsx`, `SessionComposer.tsx`, `Spinner.tsx`), locale templates (`en.json`, `zh.json`), or the `aria-label="Close"` item.
