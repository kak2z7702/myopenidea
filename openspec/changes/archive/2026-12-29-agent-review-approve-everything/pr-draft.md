# Черновик PR

Открыт 28 декабря: https://github.com/l0ng-ai/openidea/pull/14571. Ветка `feat/agent-review-approve-everything` в форке, один коммит 8a8fbac4 от `upstream/main` 327978ef. Снимки: ветка `pr-assets/review-approve-everything`.

**Title:** `feat(agents): review edits in the modes that approve everything`

**Description:**

```markdown
Closes #14421

## What and why

With **Review edits in the editor** on, an agent's edits in a mode that approves everything are now marked in the editor, with Undo and Keep. After an agent's first task new tasks start in that mode, and the option left it out, so it seemed not to work.

What counts as such a mode is what already makes the IDE answer an agent's requests by itself (`bypass_approvals`): the agent's mode (bypass permissions, Full access, Autopilot, YOLO), Copilot's allow all, or **Bypass approvals** for agents without a mode of their own. The option stays off by default, the agent never waits for the review, and modes that ask before each write stay out.

The hint under the option and the guide say so, in English and Chinese.

## How it was verified

- The two tests you asked for, in `crates/ide-host/tests/integration/agent_review.rs`, 25 of 25 runs:
  - `agent_review_covers_the_mode_that_approves_everything`: two files are marked, the turn ends with both undecided, then one is kept and the other undone.
  - `agent_review_leaves_out_a_mode_that_asks_before_each_write`.
- The table of modes (`review-modes.json`) and a switch of the mode during a turn (`mode_switch_plan_accept_bypass_default_and_toggle`): both fail without the change to `reviewable`.
- `cargo test -p ide-host --test integration agent_review`: 83 passed. `agent_review_commit_of_a_filtered_file_accepts_the_users_only` times out in some runs in my container; it is about Git filters in a mode this PR does not change, and it timed out there without the change too.
- `cargo test -p ide-agent --lib`: 1252 passed, one of them on its own: `timeout_stops_the_process_tree` failed once while a build was running and passed 3 of 3 after.
- `pnpm vitest run` for the settings, the text catalog and the review editor: 170 passed. `pnpm typecheck`, `pnpm knip`, `pnpm format:check`, `cargo fmt --all --check` and `cargo clippy -p ide-agent -p ide-host -p ide-core --all-targets -- -D warnings`: clean.
- In the running app (debug build on Linux from before a rebase over unrelated commits, a scripted agent in **Bypass permissions**): both edits were marked, Undo put one back and Keep accepted the other.
- Visible UI, before and after, same task and window size, Islands Light and Islands Dark:

  ![Editor, Islands Light](https://raw.githubusercontent.com/kak2z7702/myopenidea/e2f73631fcdf972d0e8f3f3233cd2f3e3520a97a/review-approve-everything/editor-light.png)
  ![Editor, Islands Dark](https://raw.githubusercontent.com/kak2z7702/myopenidea/e2f73631fcdf972d0e8f3f3233cd2f3e3520a97a/review-approve-everything/editor-dark.png)
  ![Settings, Islands Light](https://raw.githubusercontent.com/kak2z7702/myopenidea/e2f73631fcdf972d0e8f3f3233cd2f3e3520a97a/review-approve-everything/settings-light.png)
  ![Settings, Islands Dark](https://raw.githubusercontent.com/kak2z7702/myopenidea/e2f73631fcdf972d0e8f3f3233cd2f3e3520a97a/review-approve-everything/settings-dark.png)

- Settings / persisted data: no new keys; the queue's format is unchanged.
- Not run: the whole workspace, macOS and Windows, the app with a real agent.

## Review focus

Claude Code's Auto and Codex's Workspace access and Auto review neither approve everything nor ask before each write. The issue doesn't mention them, so they stay without review, as before.

🤖 Generated with [Claude Code](https://claude.com/claude-code)
```
