# fix(agents): bring closed files back to review when Undo All is taken back

<!-- Opened as #16249 -->

## What and why

Before: you pressed **Undo All Agent Changes**, then **Undo** in the notification. The agent's text was back in every file, but a file it had changed and that had no open tab usually wasn't on review again: its changes counted as accepted, with no Keep and Undo.

After: every file of that Undo waits for review again, with the changes it had.

The queue remembers the changes an Undo takes out by their place in the file's text. When the Undo was taken back, it was told the earlier text of each file was empty, so it found none of them and lost their places. Now it compares with the text the Undo left. New files came back before too, since for them empty is right, and so did files with an open tab, which their editor reports.

## How it was verified

- [x] Bug fix: new test `agent_review_changed_file_waits_again_when_its_undo_is_taken_back`. Of two waiting files, one with two changes is undone, brought back, undone and brought back again. Fails on main, where the file doesn't return, and passes here.
- In the desktop app on Linux, with a scripted ACP agent that changed two files and created two, one of them open in the editor: after Undo All and its take-back, the closed file it had changed was on review again 6 times of 6. On main it was missing 4 times of 4.
- `cargo test -p ide-agent --lib`: 1336 passed.
- `cargo test -p ide-host --test integration agent_review`: 107 passed, 1 failed. The failing `agent_review_commit_of_a_filtered_file_accepts_the_users_only` fails on main on this machine too, where Git is wrapped not to run filters.
- Clippy on `ide-agent` and the `ide-host` tests, and `cargo fmt --all --check` pass.
- Merges cleanly with #16244, which names this bug and changes other lines of the same files.
- Not tried: macOS, Windows, and Claude Code or another real agent.

No visible change apart from the files that return.

🤖 Generated with [Claude Code](https://claude.com/claude-code)
