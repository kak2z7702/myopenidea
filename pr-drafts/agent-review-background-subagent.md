# fix(agents): review what a background subagent edits after the turn

<!-- Opened as #16174, merged 2027-01-02 -->

## What and why

Before: with **Review edits in the editor** on, an edit that a background subagent made after its agent had ended the turn got no Keep and Undo. If the file was already waiting for you, the subagent's lines counted as accepted.

After: these edits wait for you like any other, and Undo puts back what the file held right before the subagent changed it.

The queue knows an edit is an agent's by the record of its turn, and that record was dropped as the turn ended. It now stays while a subagent works, but covers less: only a file that a subagent's edit card names, and only if it was written while that edit ran.

## How it was verified

- Bug fix: 11 tests in `agent_review_background.rs`, with a scripted ACP agent. On main 9 of them fail, here all pass. They cover several and nested subagents, a message sent while one works, a stopped and a resumed one, the mode and the setting, and your own lines in the same file, which Undo keeps.
- Still not reviewed while a subagent works: what you, another program or a background command write, also in a file the agent or the subagent edited before.
- `cargo test -p ide-agent --lib`: 1328 passed. `cargo test -p ide-host --test integration agent_review`: 99 passed, 1 failed. The failing `agent_review_commit_of_a_filtered_file_accepts_the_users_only` fails on main on this machine too, where Git is wrapped not to run filters.
- `cargo fmt --all --check` and clippy on `ide-agent` and the `ide-host` tests pass.
- Not tried: the desktop app with a real Claude Code, Codex or Copilot.

No new controls: the same Keep and Undo now show on these edits.

## Review focus

- **The time of the write.** During a turn a file's name on an edit card is enough. After it you may be working in the same file, so the file also has to be written while the edit ran, with the 2 seconds of leeway that commands already get.
- **What it leaves out.** What a subagent changes with a shell command after the turn is not reviewed, since a command doesn't say which files it writes. The guide says so now, in English and Chinese.
- **Commits.** One made outside the IDE while a subagent works leaves its changes pending, as it does beside a background command.

Edits in a turn that the agent starts by itself, for example to report on its subagent, are still missed. That will be a separate PR on top of this one.

🤖 Generated with [Claude Code](https://claude.com/claude-code)
