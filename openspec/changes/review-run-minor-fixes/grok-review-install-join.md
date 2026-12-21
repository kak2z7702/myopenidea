# Grok review — item 8, joined install result

**Verdict: APPROVE**

Branch `fix/review-install-join-result` is ready for a PR. Not pushed. No PR opened.

Worktree: `.worktrees/rv-install-join`  
Composer commit: `d6494e527fab4a97b8dea1988a1e004614bfc611`  
Follow-up commit: `454d5cb2faacbdb1253ad13151bdb4360c6f9821` (`test(tools): subscribe the joiner before flooding a full install queue`)

## What Composer changed

`InstallSlot::broadcast` used `retain(|tx| tx.try_send(..).is_ok())`. A full 256-slot joiner queue returned `TrySendError::Full`, the listener was dropped, and `join_install` treated the resulting `Disconnected` as finish. `slot.result` was still empty, so the joiner returned `"install finished without a result"` while the owner kept installing.

Composer now keeps the listener on `Full` and drops it only on `Disconnected`. That matches the proposal decision for item 8.

## Finish cannot be lost as a queued event

`InstallEvent` is only `Line` and `Progress`. There is no terminal `finished` event on the channel.

`InstallSlot::finish` writes `result` first, then `listeners.clear()`. Clearing drops the `SyncSender`s. The joiner’s terminal signal is `Disconnected` after that, or the 100 ms `recv_timeout` seeing `slot.result`.

Keeping a full listener and skipping the event can drop log and progress lines. It cannot drop finish:

1. Later `Line` / `Progress` events may be skipped while the queue is full.
2. `finish` still sets `result` and closes the channel.
3. `join_install` either drains remaining queued events and then reads `result`, times out and reads `result`, or sees `Disconnected` and reads `result` after the loop.

The joiner does not hang, and it does not return `"install finished without a result"`, as long as `finish` runs. The production fix is complete for the reported bug.

## Composer’s test was too weak

`joined_install_survives_a_full_event_queue` spawned the owner first, then called `join_install` on the test thread. The owner could broadcast all 1_000 lines before the joiner was on `listeners`. In that schedule the queue never filled, `finish` later published the result, and the test passed even with the old drop-on-full `broadcast`.

On this machine, Composer’s test passed 25/25 times against the **old** `retain(|tx| tx.try_send(..).is_ok())` code. The agent log’s before-fix failure was a lucky schedule, not a reliable reproduction.

The assertion did cover the owner result (`version == "2.0"`), not only log lines. The missing piece was making the joiner subscribe before the flood.

## Follow-up

- Subscribe the joiner first and wait until `listeners` is non-empty, then flood 1_000 lines, keep the install open for 500 ms, then `finish`.
- Against old `broadcast`, the strengthened test failed 10/10 with `"install finished without a result"`.
- Against the fix, it returns the owner’s `Ok`.
- Added `joined_install_gets_the_result_when_finish_races_a_full_queue`: subscribe, flood, `finish` immediately while the slow joiner still has a full queue. The joiner must get the owner result and must not hang. This case also passed on old `broadcast`, because `finish` sets `result` before the joiner drains; it is a finish-path check, not the original regression.

Deleted untracked `crates/ide-tools/marksman-2024-12-18` (`#!/bin/sh` / `echo 2024-12-18`). `cargo test -p ide-tools` recreates it in the package directory; it was deleted again and not committed.

## Tests

`CARGO_TARGET_DIR` = worktree `target/`.

| Command                                                                                             | Result                                                |
| --------------------------------------------------------------------------------------------------- | ----------------------------------------------------- |
| `cargo test -p ide-tools joined_install_survives_a_full_event_queue` (Composer test, old broadcast) | 25/25 passed — did not reproduce                      |
| `cargo test -p ide-tools joined_install_survives_a_full_event_queue` (strengthened, old broadcast)  | 10/10 failed with `install finished without a result` |
| `cargo test -p ide-tools joined_install_` (fix + strengthened tests)                                | 2 passed                                              |
| `cargo test -p ide-tools`                                                                           | 224 passed, 1 ignored                                 |
| `cargo fmt --all`                                                                                   | ok                                                    |

## Remaining risks

- A slow joiner can miss log and progress events while its queue is full. The install result is still delivered. The joiner UI may show a gap in the log.
- `join_install` still treats any `Disconnected` as finish. That is correct only because `broadcast` no longer drops a live full listener, and `finish` sets `result` before clearing listeners.
- The tests drive `InstallSlot` directly. They do not run a real `npm` install from a second window.
- Cancel while the joiner queue is full is unchanged and untested here.
