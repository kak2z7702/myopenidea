# Черновик PR

Открыт 28 декабря: PR 14572 в l0ng-ai/openidea. Проверки сделаны на коммите 86f591a1 от `main` 327978ef.

**Title:** `fix(agents): don't count lines of an undone refactoring as the agent's`

**Description:**

```markdown
Follow-up to #14363, which left this case open.

## What and why

With **Review edits in the editor** on, undoing or redoing a refactoring while an agent was working could put your own lines among the agent's changes. Undo in the review then removed them too.

Undo and redo write closed files straight to disk and told the review queue only at the end, so a file read in between passed for the agent's edit. The queue now hears before the files are written and leaves them alone until they are.

The opposite could happen too: what the agent wrote over a file before the undo was finished counted as yours and never came up for review. The queue now takes your text from the copy the undo restored, not from the disk.

## How it was verified

- Bug fix, two new tests in `crates/ide-host/tests/integration/agent_review.rs`, one for each case: `agent_review_a_refactoring_undone_or_redone_during_a_turn_is_the_users` and `agent_review_what_the_agent_writes_during_an_undo_is_its_own`. Both fail without the fix. With it they passed 100 of 100 runs, 4 at a time, together with the existing test of an undone rename.
- New unit test `observers_hear_before_and_after_files_are_put_back`: undo, redo and the rollback of a failed refactoring announce the files before and after.
- `cargo test -p ide-host --test integration agent_review`: 83 passed. `cargo test -p ide-agent --lib`: 1252 passed, 6 ignored. `cargo test -p ide-workspace`: 399 and 151 passed.
- `cargo fmt --all --check` and `cargo clippy -p ide-agent -p ide-workspace -p ide-host --all-targets -- -D warnings` are clean.
- Not run: the whole workspace, macOS and Windows, the app with a real agent.
- No visible change.

## Review focus

- `DocumentObserver::restoring` is new, and `restored` now gets each path with the copy it was put back from. It runs before the undo record that owns the copies is dropped.
- `Unheard::read`: a file is passed over while it is being put back. If the disk holds other text once that is over, the file is read again.

🤖 Generated with [Claude Code](https://claude.com/claude-code)
```
