# review-feat-a-remote-reconnect-single-flight

Status: implemented. Not pushed. No PR.

Worktree: `/Users/alex/GolandProjects/myopenidea/.worktrees/rv-remote-reconnect`
Branch: `fix/review-remote-reconnect`
Base: `c79491561` (`upstream/main` after fetch)
Commit: `91cc31f38150e0d621454a6b740e8f1f43756a4e`

```
fix(remote): run one reconnect at a time

The retry loop and a focus or online event could both connect, and the first to finish cleared the in-flight flag early.
```

The pre-commit hook appended `Co-authored-by: Grok Build <cursoragent@cursor.com>`. Not amended.

## Confirmed on that base

`reconnectRemote` in `src/platform/remote.ts` set `reconnecting` and called `connectOrReplace` with no in-flight promise. `retry` in `src/features/remote-dev/reconnect.ts` awaits `reconnectRemote` after the delay and does not look at `reconnecting`. `online` and `focus` call `tryPassiveReconnect`, which starts `reconnectRemote` when `lost` is set and `reconnecting` is false. Whichever attempt finished first cleared `reconnecting` in `finally`. `switchRemoteTransport` and `upgradeRemoteServer` used the same flag and their own `finally`.

Not already a single shared promise. Retry did not join an in-flight attempt.

## Fix

Frontend only. `src-tauri` generation logic is unchanged.

- One in-flight promise per session (`remoteLocation` of target + root). Concurrent `reconnectRemote` callers, including background retry, get that promise.
- Before clearing the project and before clearing `reconnecting`, the attempt must still be the current one. A stale attempt throws `Remote connection cancelled` and does not publish or clear the newer attempt's flag.
- `switchRemoteTransport` uses the same flight, so it does not start a second `remoteConnect` or clear `reconnecting` while that attempt is current.
- `upgradeRemoteServer` uses the same flight so its old `finally` cannot clear another attempt. No separate test for upgrade.
- `retry` still awaits `reconnectRemote()`. That call is the join. The comment in `reconnect.ts` says so. `reconnect.test.ts` mocks `reconnectRemote`, so it checks that retry calls through while online's attempt is pending and does not take the next delay. The one-connect assertion is in `remote.test.ts` with a delayed `remoteConnect`.

## Tests

`pnpm vitest run src/platform/remote.test.ts src/features/remote-dev/reconnect.test.ts`

Before the fix (5 failed, 22 passed):

```
 FAIL  src/platform/remote.test.ts > reconnect single flight > runs one remoteConnect when reconnectRemote overlaps itself
AssertionError: expected [ [ false, false ], [ false, false ] ] to deeply equal [ [ false, false ] ]

- Expected
+ Received

  [
    [
      false,
      false,
    ],
+   [
+     false,
+     false,
+   ],
  ]

 FAIL  src/platform/remote.test.ts > reconnect single flight > joins the retry loop to a reconnect online already started
 FAIL  src/platform/remote.test.ts > reconnect single flight > joins the retry loop to a reconnect focus already started
AssertionError: expected [ [ false, false ], [ false, false ] ] to deeply equal [ [ false, false ] ]

- Expected
+ Received

  [
    [
      false,
      false,
    ],
+   [
+     false,
+     false,
+   ],
  ]

 FAIL  src/platform/remote.test.ts > reconnect single flight > does not let switchRemoteTransport start a second connect
AssertionError: expected [ [ false, false ], [ false, true ] ] to deeply equal [ [ false, false ] ]

- Expected
+ Received

  [
    [
      false,
      false,
    ],
+   [
+     false,
+     true,
+   ],
  ]

 FAIL  src/platform/remote.test.ts > reconnect single flight > does not clear the project or reconnecting when a stale attempt finishes
AssertionError: expected { outcome: 'resolved', …(3) } to deeply equal { …(4) }

- Expected
+ Received

  {
-   "outcome": "Remote connection cancelled",
-   "projectName": "app",
-   "reconnecting": true,
-   "sessionHost": "other",
+   "outcome": "resolved",
+   "projectName": "from-host",
+   "reconnecting": false,
+   "sessionHost": "box",
  }

 Test Files  1 failed | 1 passed (2)
      Tests  5 failed | 22 passed (27)
```

After the fix: 2 files, 27 tests passed.

Public signatures are still `Promise<void>` and `Promise<RemoteUpgradeResult | null>`. `pnpm typecheck` was not run.

## Not verified

- The app was not launched. No GUI check.
- Full `pnpm test` was not run.
- Two concurrent `connectOrReplace` / `attachRemote` calls on `openidea-server` were not run. Backend generation was not changed.
- Project reload, an extra `remoteConnectionLost`, and unsaved edits during reconnect were not exercised against a host.
- `upgradeRemoteServer` shares the flight but has no new test.
