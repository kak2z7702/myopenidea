# Черновик PR

Не открываем, пока не скажет Алекс. PR идёт вторым, после `agent-changes-uncommitted-base`: ветка стоит поверх него и берёт его функцию `at_task_start`. Перед открытием ребейзим на `main` с уже принятым первым PR.

Проверки ниже сделаны на коммите 138abd5f1. Снимки лежат в файлах задачи, имена в угловых скобках. Перед открытием их надо загрузить и подставить ссылки.

**Title:** `fix(agents): roll a grouped file back to what its diff shows`

**Description:**

```markdown
## What and why

In a task started in an existing worktree, rolling back a file from the grouped Changes list could remove work the agent had already committed. The list, the diff and the dialog compared the file with the last commit, while the rollback restored its copy from the start of the task, if the file had uncommitted edits then.

Such a file is now compared with that copy until a commit changes it, and with the last commit after that, in the list, the diff and the rollback alike. The dialog says that uncommitted edits from before the task are kept, and names the files where they aren't because the last commit left them out.

Builds on #<first PR>, which adds `at_task_start`.

## How it was verified

- Bug fix: `the_group_view_keeps_committed_work_when_rolling_back_a_file_changed_before_the_task`, `the_group_view_compares_an_uncommitted_file_with_how_the_task_found_it` and `the_group_view_shows_an_untracked_file_from_before_the_task_as_modified` fail on `main` and pass here, with LF and CRLF. On `main` the first one ends with `base, mine` on disk instead of the committed `base, mine, agent`.
- `cargo test --locked -p ide-agent --lib`: 1217 passed, 0 failed, 6 ignored. `cargo clippy --locked --workspace --all-targets -- -D warnings`, `cargo fmt --all --check`, `pnpm typecheck`, `pnpm lint`, `pnpm format:check` and `pnpm knip` are clean. `export_bindings` leaves `src/bindings.ts` unchanged.
- `pnpm test`: 44984 passed, 4 failed, 81 skipped. The 4 are in `ProjectView.test.tsx`, which this change doesn't touch; run on its own that file passes, 106 of 106.
- Ran the app on Linux (Xvfb) with a script speaking ACP in place of an agent. On `main` the dialog promises the last commit and the committed `count` line is gone from `cart.ts` after the rollback. Here it stays.
- Not run: `pnpm e2e`, `cargo test --workspace`, a real agent on macOS.
- Visible UI, `main` and then this branch: <before-list-light, after-list-light>, <before-list-dark, after-list-dark>, <before-dialog-light, after-dialog-light>, <before-dialog-narrow, after-dialog-narrow>, a file whose earlier edits are kept <after-dialog-one-light>, after the rollback <before-rolled-light, after-rolled-light>.
- IPC: `AgentChanges` gains two optional lists, `fromStart` and `dropsEarlierEdits`. With an older `openidea-server` they are absent and the view works as before.
- Not affected: committed files, Whole Task without grouping, Last Turn, tasks in a new worktree or in the project's checkout, Subversion.

## Review focus

`TaskBase::uncommitted_before` decides which files go back to the start of the task; the list, `base_text` and `rollback_changes` all use it. `drops_lines` decides when the dialog warns. It warns when it can't tell (no saved copy, binary or large files).

🤖 Generated with [Claude Code](https://claude.com/claude-code)
```
