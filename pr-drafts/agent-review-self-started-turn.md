# fix(agents): review the turns an agent starts by itself

<!-- Opened as #16216, merged 2027-01-02 -->

## What and why

Before: an agent can go on without a message from you. Claude Code, for one, wakes up when its background subagent is done. With **Review edits in the editor** on, what it then wrote got no Keep and Undo.

After: these edits wait for you by the same rules as in any turn: the setting is on and the mode is one that is reviewed. Undo puts back what the file held when the agent woke up, so what you or another program changed before that stays.

Such a turn was shown as running, but the review queue never heard of it. It is recorded now as it begins, with its own snapshot of the checkout, and ends with the agent's idle report.

Where that report never comes, as when the agent is closed or crashes, the next full comparison of the checkout ends the record, but only one that began after the agent was done. The record #16174 keeps for subagents now ends the same way: a comparison already under way could drop it and lose the last edit.

Follows #16174, which keeps the record while background subagents work.

## How it was verified

- Bug fix: 7 new tests in `agent_review_background.rs`, with a scripted ACP agent. Without the fix 6 of them fail, here all pass. They cover edits others made before and during such a turn, a message sent during it, a stopped one, one that begins while the turn before still settles, a subagent it resumes, the mode and the setting. One more, in `ide-agent`, has the agent write a file and stop while a comparison is under way.
- `cargo test -p ide-agent --lib`: 1329 passed. `cargo test -p ide-host --test integration agent_review`: 106 passed, 1 failed. The failing `agent_review_commit_of_a_filtered_file_accepts_the_users_only` fails on main on this machine too, where Git is wrapped not to run filters.
- `cargo fmt --all --check` and clippy on `ide-agent` and the `ide-host` tests pass.
- Not tried: the desktop app with a real Claude Code, Codex or Copilot.

No new controls: the same Keep and Undo now show on these edits.

## Review focus

- **Is the snapshot in time?** The IDE learns of such a turn when the agent sends its first model request, and takes the snapshot before it handles the agent's next update. An edit needs the model's answer first. In a very large repository it could still win; it is then missed, as today, and nothing of yours is put on review.
- **Names from the turn before.** An edit card that had finished before the agent woke up doesn't make a file the agent's in the new turn.

🤖 Generated with [Claude Code](https://claude.com/claude-code)
