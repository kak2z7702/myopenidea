# PR

Открыт 27 декабря: https://github.com/l0ng-ai/openidea/pull/14332, коммит c4ff2f709. Проверки сделаны на этом коммите, после переноса на `main` с принятым PR 14309. Снимки лежат в ветке `pr-assets/agent-changes-group-rollback`.

**Title:** `fix(agents): roll a grouped file back to what its diff shows`

**Description:**

```markdown
## What and why

In a task started in an existing worktree, rolling back a file from the grouped Changes list could remove work the agent had already committed. The list, the diff and the dialog compared the file with the last commit, while the rollback restored its copy from the start of the task, if the file had uncommitted edits then.

Such a file is now compared with that copy until a commit changes it, and with the last commit after that, in the list, the diff and the rollback alike. The dialog says that uncommitted edits from before the task are kept, and names the files where they aren't because the last commit left them out.

Builds on #14309, which adds `at_task_start`.

## How it was verified

- Bug fix: `the_group_view_keeps_committed_work_when_rolling_back_a_file_changed_before_the_task`, `the_group_view_compares_an_uncommitted_file_with_how_the_task_found_it` and `the_group_view_shows_an_untracked_file_from_before_the_task_as_modified` fail on `main` and pass here, with LF and CRLF. On `main` the first one ends with `base, mine` on disk instead of the committed `base, mine, agent`.
- `cargo test --locked -p ide-agent --lib`: 1218 passed, 0 failed, 6 ignored. `cargo clippy --locked --workspace --all-targets -- -D warnings`, `cargo fmt --all --check`, `pnpm typecheck`, `pnpm lint`, `pnpm format:check` and `pnpm knip` are clean. `export_bindings` leaves `src/bindings.ts` unchanged.
- `pnpm vitest run src/features/agents src/features/vcs src/platform/locales src/platform/i18n.test.ts`: 5871 passed, 10 skipped.
- Ran the app on Linux (Xvfb) with a script speaking ACP in place of an agent, before the rebase onto the merged #14309; the change itself is the same. On `main` (6d0957926) the dialog promises the last commit and the committed `count` line is gone from `cart.ts` after the rollback. Here it stays.
- Not run: `pnpm e2e`, `cargo test --workspace`, a real agent on macOS.
- Visible UI: before and after below.
- IPC: `AgentChanges` gains two optional lists, `fromStart` and `dropsEarlierEdits`. With an older `openidea-server` they are absent and the view works as before.
- Not affected: committed files, Whole Task without grouping, Last Turn, tasks in a new worktree or in the project's checkout, Subversion.

| | Before | After |
|---|---|---|
| List and diff, Islands Light | ![before](https://raw.githubusercontent.com/kak2z7702/myopenidea/pr-assets/agent-changes-group-rollback/agent-changes-group-rollback/1-list-light-before.png) | ![after](https://raw.githubusercontent.com/kak2z7702/myopenidea/pr-assets/agent-changes-group-rollback/agent-changes-group-rollback/1-list-light-after.png) |
| List and diff, Islands Dark | ![before](https://raw.githubusercontent.com/kak2z7702/myopenidea/pr-assets/agent-changes-group-rollback/agent-changes-group-rollback/1-list-dark-before.png) | ![after](https://raw.githubusercontent.com/kak2z7702/myopenidea/pr-assets/agent-changes-group-rollback/agent-changes-group-rollback/1-list-dark-after.png) |
| Rollback All, Islands Light | ![before](https://raw.githubusercontent.com/kak2z7702/myopenidea/pr-assets/agent-changes-group-rollback/agent-changes-group-rollback/2-dialog-light-before.png) | ![after](https://raw.githubusercontent.com/kak2z7702/myopenidea/pr-assets/agent-changes-group-rollback/agent-changes-group-rollback/2-dialog-light-after.png) |
| Rollback All, Islands Dark | ![before](https://raw.githubusercontent.com/kak2z7702/myopenidea/pr-assets/agent-changes-group-rollback/agent-changes-group-rollback/2-dialog-dark-before.png) | ![after](https://raw.githubusercontent.com/kak2z7702/myopenidea/pr-assets/agent-changes-group-rollback/agent-changes-group-rollback/2-dialog-dark-after.png) |
| Narrow window | ![before](https://raw.githubusercontent.com/kak2z7702/myopenidea/pr-assets/agent-changes-group-rollback/agent-changes-group-rollback/3-dialog-narrow-before.png) | ![after](https://raw.githubusercontent.com/kak2z7702/myopenidea/pr-assets/agent-changes-group-rollback/agent-changes-group-rollback/3-dialog-narrow-after.png) |
| After rolling back `cart.ts` | ![before](https://raw.githubusercontent.com/kak2z7702/myopenidea/pr-assets/agent-changes-group-rollback/agent-changes-group-rollback/5-rolled-back-before.png) | ![after](https://raw.githubusercontent.com/kak2z7702/myopenidea/pr-assets/agent-changes-group-rollback/agent-changes-group-rollback/5-rolled-back-after.png) |

A file whose earlier edits are kept:

![dialog](https://raw.githubusercontent.com/kak2z7702/myopenidea/pr-assets/agent-changes-group-rollback/agent-changes-group-rollback/4-dialog-kept-after.png)

## Review focus

`TaskBase::uncommitted_before` decides which files go back to the start of the task; the list, `base_text` and `rollback_changes` all use it. `drops_lines` decides when the dialog warns. It warns when it can't tell (no saved copy, binary or large files).

🤖 Generated with [Claude Code](https://claude.com/claude-code)
```
