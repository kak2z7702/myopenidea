# Agent log: review-data-notebook-output-limit-kills-kernel

Implemented. Not pushed. No PR.

## Worktree

- Path: `/Users/alex/GolandProjects/myopenidea/.worktrees/rv-notebook-output`
- Branch: `fix/review-notebook-output-limit`
- Base: `e47eaefabc3777bd1c43770679057f6f1dbf8cc1` (`upstream/main` at the time the worktree was created)
- Commit: `a69410be6d15f9d25582d8071b97ec8c77bdeee4`
- Message: `fix(notebook): keep the kernel alive when output is truncated`
- After the commit the tracking ref `upstream/main` had moved; `git status` showed `ahead 1, behind 10`. Not rebased, not pushed.

## Step 1 — bug still on that base

Yes. `Budget::add` returned `IdeError::unavailable("kernel output exceeded 32 MiB or 10000 messages; execution stopped")`. `Session::run` used `budget.add(frame.bytes)?`. `supervise` treats any non-`Cancelled` error as fatal and calls `session.shutdown()`.

## What changed

Exceeding the per-execution output budget no longer returns an error. `Budget::decide` returns `Forward`, `Truncated { reason }`, or `Drop`. Only iopub frames whose kind is in `is_output`, except `error`, spend the budget. The crossing frame is not forwarded; one `KernelOutput { kind: "output_truncated", content: {"reason": "messages"|"bytes"} }` is sent. Later output frames are dropped. `completion.observe` and `timing` still run for every frame of the request. The kernel is not shut down. Limits stay 32 MiB and 10_000 messages. One message over 8 MiB and a queue over 16 MiB stay fatal. IPC types were not changed. `src/bindings.ts` is untouched.

The frontend keeps `NotebookSession.truncated` (updated in `channel.onmessage` before the 256-event buffer, cleared on `iopub.status.busy` for that cell) and draws the catalog notice under the cell output.

## Tests that failed before the fix

- `cargo nextest run -p ide-notebook -E 'test(output_budget)'` — did not compile. `error: could not compile ide-notebook (lib test) due to 32 previous errors`. `Budget::decide` and `BudgetDecision` did not exist (`E0599`, `E0433`). That is the old `add() -> IdeResult` path.
- `pnpm vitest run src/features/notebook/session.test.ts` — `1 failed | 54 passed`. `records output truncation before the buffer and clears it when the cell starts again`: `TypeError: Cannot read properties of undefined (reading 'has')` at `session.truncated`.
- `pnpm vitest run src/features/notebook/runCell.test.tsx -t "truncation notice"` — `1 failed | 50 skipped`. Same missing `truncated` (`reading 'add'`).

Real-kernel tests were not run before or after. See below.

## Tests after the fix

- `cargo nextest run -p ide-notebook -E 'test(output_budget)'` — `1 passed`, 69 skipped.
- `cargo nextest run -p ide-notebook` — `50 passed`, 20 skipped (ignored kernel tests, including the two new `output_limit_*` tests).
- `cargo nextest run -p ide-host -E 'test(output_truncated)'` — `1 passed`, 2213 skipped. `output_truncated_marker_is_delivered_without_revising_the_document`.
- `cargo nextest run -p ide-host --no-fail-fast` — `2100 passed`, `3 failed`, 111 skipped. The three failures are not in notebook code:
  - `mcp_secrets::a_projects_own_values_stay_in_its_file` fails alone. A local-history blob under the test temp dir contains the fixture secret. Same blob hash on every run.
  - `mcp_secrets::user_server_values_stay_out_of_the_user_settings` passed when run with the other secret tests, failed inside the full suite.
  - `workspaces::java_launch_builds_the_owning_workspace_reactor` fails alone (`class_paths` does not contain the expected output dir).
  - `agent_automations::safety_ceilings_trust_reload_...` timed out under the full suite (`45s waiting for ChatOnly OneShot`) and passed when run alone.
- `pnpm vitest run src/features/notebook` — 13 files, `199 passed`.
- `pnpm vitest run src/platform/locales/textCatalog.test.ts src/platform/i18n.test.ts` — `83 passed`, 9 skipped.
- `pnpm typecheck` — exit 0.
- `pnpm lint` — exit 0. Warnings are in other features, none in the notebook files.
- `pnpm format:check` — all matched files use the correct format.
- `cargo fmt --all` — exit 0. `cargo fmt -p ide-notebook -p ide-host` again after the clippy fix.
- `cargo clippy -p ide-notebook -p ide-host --all-targets -- -D warnings` — exit 0 after the new kernel test stopped holding a `MutexGuard` across `await` and used `contains` instead of `iter().any()`. The first clippy run failed on those three lints in `kernel_runtime.rs` only.
- `git diff --stat src/bindings.ts` — empty.

## Real kernel

No Python with ipykernel.

- `OPENIDEA_TEST_PYTHON` was unset.
- Checked and none import `ipykernel`: `/Library/Frameworks/Python.framework/Versions/3.13/bin/python3` (3.13.9), `/usr/bin/python3`, `/usr/local/bin/python3`, `/opt/homebrew/bin/python3.14`, `/opt/homebrew/bin/python3.10`, `/Users/alex/.local/share/uv/python/cpython-3.12-macos-aarch64-none/bin/python3.12`.
- `mdfind` and a site-packages search found no `ipykernel` directory.

So these were not run:

- `OPENIDEA_TEST_PYTHON=<python> cargo test -p ide-notebook --test kernel_runtime -- --ignored output_limit`
- the existing `process_death_and_output_overflow_fail_explicitly_and_can_restart`

The two ignored tests are in the commit: `output_limit_message_flood_truncates_and_keeps_the_kernel` (`print` loop of 12_000 with `time.sleep(0.001)`) and `output_limit_byte_flood_truncates_and_keeps_the_kernel` (seven 5 MiB `display`s).

## Docs and e2e

- `docs/en/guide/notebook.mdx` and `docs/zh/guide/notebook.mdx`, section Outputs: 32 MiB and 10,000 messages, one truncation notice, kernel and variables stay, notice is not saved.
- `mint` is not on `PATH` and there is no `docs/package.json` or local `mint` binary. `npx mint broken-links` was not run.
- Notebook Playwright specs exist and boot the workbench in the browser through Vite. They do not start the desktop app. `OPENIDEA_E2E_PORT=1477 pnpm exec playwright test e2e/notebookRunCell.spec.ts e2e/notebookScroll.spec.ts` — 2 passed, 4 failed in `bootWorkbench` (`getByRole('tree', { name: 'Project' })` not visible). Retry `OPENIDEA_E2E_PORT=1478 ... --workers=1` — `6 passed`.

## GUI

не проверяли. Tasks 5.2 and 5.3 (Islands Light / Islands Dark, narrow window, Interrupt during and after truncation) were not run. The desktop app was not launched.

## Files in the commit

- `crates/ide-notebook/src/kernel/transport.rs`
- `crates/ide-notebook/src/kernel/transport_tests.rs`
- `crates/ide-notebook/tests/kernel_runtime.rs`
- `crates/ide-host/src/notebook.rs`
- `src/features/notebook/session.ts`
- `src/features/notebook/session.test.ts`
- `src/features/notebook/NotebookEditor.tsx`
- `src/features/notebook/runCell.test.tsx`
- `src/platform/locales/text/en.json`
- `src/platform/locales/text/zh.json`
- `docs/en/guide/notebook.mdx`
- `docs/zh/guide/notebook.mdx`
