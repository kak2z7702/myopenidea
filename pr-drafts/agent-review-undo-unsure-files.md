# fix(agents): name files the agent may not have changed before Undo All

<!-- Opened as #16244 -->

## What and why

While a command or subagent of the agent runs, every write to the checkout counts as the agent's: a command doesn't say which files it changes. So a file you edit in a terminal meanwhile waits for review too, and **Undo All Agent Changes** takes your edit back. The question before it named new files of unknown origin, but not existing ones, and said "Your changes beside them stay".

Now it lists them apart: files that no edit of the agent names. What goes on review stays the same, and so does Undo of one change or one file. Edits made in the IDE's editor were never affected.

## How it was verified

- [x] Bug fix: the dialog's test in `undo.test.ts` now has an existing file of unknown origin, and fails with main's dialog. In the new `a_change_no_edit_names_is_marked_as_of_an_unknown_author`, a subagent edits one file while another is written outside the IDE: only the second is marked, the mark comes back with the undone text, and a later edit of the agent takes it off.
- [x] Visible UI, in the desktop app on Linux with a scripted ACP agent. `README.md` was written outside the IDE while the agent's command ran:

  |               | Before | After |
  | ------------- | ------ | ----- |
  | Islands Light | ![Before, Islands Light: README.md is not named](https://raw.githubusercontent.com/kak2z7702/myopenidea/pr-assets/agent-review-undo-unsure/before-light.png) | ![After, Islands Light: README.md is listed apart](https://raw.githubusercontent.com/kak2z7702/myopenidea/pr-assets/agent-review-undo-unsure/after-light.png) |
  | Islands Dark  | ![Before, Islands Dark: README.md is not named](https://raw.githubusercontent.com/kak2z7702/myopenidea/pr-assets/agent-review-undo-unsure/before-dark.png) | ![After, Islands Dark: README.md is listed apart](https://raw.githubusercontent.com/kak2z7702/myopenidea/pr-assets/agent-review-undo-unsure/after-dark.png) |

- Persisted data: the saved queue keeps its format. A queue saved by an older version may list an existing file here although the agent named it, until you decide on that file.
- `cargo test -p ide-agent --lib`: 1333 passed. `cargo test -p ide-host --test integration agent_review`: 107 passed, 1 failed. The failing `agent_review_commit_of_a_filtered_file_accepts_the_users_only` fails on main on this machine too, where Git is wrapped not to run filters.
- `pnpm vitest run src/features/agents/review` with the two text catalog tests: 198 passed. Clippy on `ide-agent` and the `ide-host` tests, `cargo fmt --all --check`, typecheck and lint pass.
- Seen in the app, and left alone: after Undo in the notification takes Undo All back, a file that was changed, not created, and has no open tab usually doesn't return to review. Main does the same.
- Not tried: macOS, Windows, and Claude Code or another real agent.

## Review focus

- **A longer question.** A formatter or generator the agent runs changes files no edit names, so all of them are listed. The dialog's body scrolls.
- **What stays silent.** If the agent itself edited the file, someone else's line in it gets no warning: the IDE can't tell lines of one file apart.

🤖 Generated with [Claude Code](https://claude.com/claude-code)
