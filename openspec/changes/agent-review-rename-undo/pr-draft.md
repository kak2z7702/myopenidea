# Черновик PR

Открыт 27 декабря: https://github.com/l0ng-ai/openidea/pull/14356. Ветка перенесена на `main` c4ea8e60, проверки повторены на коммите 47c2fad0. PR про лимит очереди (14355) меняет тот же `review.rs`, ветки сливаются без конфликтов.

**Title:** `fix(agents): keep an agent's pending changes when a rename is undone`

**Description:**

```markdown
Follow-up to #13655, the last of the three points left for separate PRs.

## What and why

With **Review edits in the editor** on, undoing a rename refactoring dropped the pending changes of the renamed file: the marks, Keep and Undo were gone. So did renaming or moving a file or folder in the project tree, and undoing that. The files themselves were not touched.

The review queue knows a file by its path and was told about a move only when a workspace edit was first applied. Now undo and redo of that edit, moves from the project tree and their undo tell it too. Undo and redo also report the text they put back, such as the class name, so it isn't left out of the queue or taken for the agent's.

While testing I found a rarer way to lose the same changes: a look at the disk between the move and the queue hearing of it took the file for deleted. The queue now forgets nothing while the IDE is moving files.

## How it was verified

- Bug fix, three new tests in `crates/ide-host/tests/integration/agent_review.rs`:
  - `agent_review_rename_undone_and_redone_keeps_what_waits`: a rename that also changes the name inside the file, undone and redone twice, with the file closed and open. Fails on `main` with "no pending edits".
  - `agent_review_file_move_and_its_undo_keep_what_waits`: a folder renamed with a reference update, then undone. Fails on `main` the same way.
  - `agent_review_a_scan_during_a_file_move_forgets_nothing`. Fails without the new check.
  - The first two end with Undo of the agent's change and compare the file with the original text. All three passed 40 of 40 runs, 5 at a time.
- `cargo test -p ide-agent --lib`: 1239 passed, 0 failed, 6 ignored. In an earlier run `a_compaction_without_its_token_count_reads_the_context_usage` and `stopping_kills_the_whole_tree` failed once; neither uses the review queue, and both passed 10 of 10 on their own.
- `cargo test -p ide-workspace --lib`: 397 passed, 1 failed. `a_file_cut_short_by_undo_is_put_back_in_place_by_its_rollback` fails there on `main` too, because the tests ran as root; as an ordinary user it passes.
- `cargo test -p ide-host --test integration agent_review`: 78 passed, 1 failed. `agent_review_commit_of_a_filtered_file_accepts_the_users_only` fails there on `main` too: Git on that machine is set up not to run filter programs while comparing files.
- `cargo fmt --all --check` and `cargo clippy -p ide-workspace -p ide-agent -p ide-host --all-targets -- -D warnings` are clean.
- Not run: the whole workspace, macOS and Windows, the app with a real agent.
- No new UI. With the option off and nothing waiting, no extra work is done.

## Review focus

- #14355 changes the same `review.rs`. The two branches merge without conflicts.
- `DocumentObserver::restored` is new. Undo writes closed files straight to disk, so the queue had no other way to learn that this text is the user's.
- Not fixed here: while an agent is working, a line that your own refactoring changes can be counted as the agent's if the disk is being read at that moment. No rename is needed for it. The new tests rename after the turn has ended for that reason.

🤖 Generated with [Claude Code](https://claude.com/claude-code)
```
