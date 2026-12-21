# review-feat-a-agent-events-lost-on-snapshot

Status: implemented. Not pushed. No PR.

Worktree: `/Users/alex/GolandProjects/myopenidea/.worktrees/rv-agent-events`
Branch: `fix/review-agent-events-snapshot`
Base: `51319a130` (`upstream/main` after fetch)
Commit: `fff5fcac39cd7e320dfe908f4b9a42a75db7f8ac`

```
fix(agents): replay events that arrive during a snapshot

Events during the snapshot load were applied only on resume, so a status change or removal in that window was lost.
```

The pre-commit hook appended `Co-authored-by: Grok Build <cursoragent@cursor.com>`. Not amended.

## Confirmed on that base

Cold start did not buffer. `connect()` in `src/features/agents/store.ts` set `pending` only when `resume` or a phone workspace `key` was set. `agents/index.ts` calls `connect()` with no signal, so that path applied `channel.onmessage` immediately. The snapshot `setState` then replaced `tasks` and `unread`.

The resume path already buffered and replayed after `setState`. Entry reloads (`refresh` / `loadEntries`) were already inside `if (resume)`.

Not already fixed. Both paths did not buffer.

## Fix

Frontend only. `ide-agent`, `ide-host`, and the subscribe commands are unchanged.

- `pending` is always `[]`. Events are replayed after the snapshot `setState` on the start path and on resume.
- `refresh` is still filled only when `resume` is set, so history reload stays resume-only.
- On subscribe failure, and when this generation is stale or `resume` is aborted, `accepting` is set false and `pending` is dropped. The callback stays installed but returns before `push` or `onEvent`, so it cannot retain later events.
- Generation and cancellation checks stay in the callback.
- No `updated_ms` comparison. A buffered event older than the snapshot is still applied, same as resume. `updated_ms` is not a total order across event kinds.

Side effects of applying an event on top of the snapshot (once, in arrival order):

- `task`: replaces that task. Unread is updated only when the flag flips (`prev.unread`). Replaying an already-unread task does not call `agentMarkRead`. A second identical task event does not close tabs or refresh changes again, because those branches require a status change.
- `removed`: deletes the task and its unread bit. A second `removed` runs the same cleanup again (`closeInput` once per event). It does not call `agentMarkRead` and does not bring the task back.
- `attention`: `markUnread` is a no-op when the set already contains the task. `notifyAttention` runs once per replayed event.
- Events that arrived before a failed subscribe are discarded with the buffer. They are not applied onto the previous task list.

## Tests

`pnpm vitest run src/features/agents/store.test.ts`

Before the fix (8 failed, 4 passed):

```
 FAIL  keeps a task status that arrives before the snapshot resolves
AssertionError: expected 'running' to be 'ready'

 FAIL  drops a task removed before the snapshot resolves
AssertionError: expected true to be false

 FAIL  keeps attention that arrives before the snapshot and notifies once
AssertionError: expected false to be true

 FAIL  does not mark read when replaying an unread task the snapshot already has
AssertionError: expected 'running' to be 'ready'

 FAIL  replays a task event that is older than the snapshot
AssertionError: expected 'ready' to be 'running'

 FAIL  applies a repeated removal without restoring the task
AssertionError: expected true to be false

 FAIL  does not keep events after the initial subscribe fails
AssertionError: expected { tasks: [ 'during', …(5) ], …(1) } to deeply equal { tasks: [], pushes: +0 }

- Expected
+ Received

  {
    "pushes": 0,
-   "tasks": [],
+   "tasks": [
+     "during",
+     "later-0",
+     "later-1",
+     "later-2",
+     "later-3",
+     "later-4",
+   ],
  }

 FAIL  does not keep events after a resumed subscribe fails
AssertionError: expected { tasks: [], pushes: 5 } to deeply equal { tasks: [], pushes: +0 }

- Expected
+ Received

  {
-   "pushes": 0,
+   "pushes": 5,
    "tasks": [],
  }

 Test Files  1 failed (1)
      Tests  8 failed | 4 passed (12)
```

The first failure-test run used `vi.spyOn(Array.prototype, "push")` and died with `RangeError: Maximum call stack size exceeded`. The counter was switched to the original `push` before the product fix. The output above is that second before-fix run.

After the fix, on the committed files:

```
 Test Files  1 passed (1)
      Tests  12 passed (12)
```

Also `src/features/agents/recovery.test.tsx` (connect / old channel): 23 passed across both files. Not required.

## Not verified

- App not launched. No Tauri delivery order check.
- `pnpm typecheck` not run. No public types changed.
- Full `pnpm test` not run. Other agent suites (unread, task project, tool output) were not run.
- Backend protocol, disk loss, and a real mobile `DecompressionStream` delay were not exercised.
