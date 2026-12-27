# Черновик PR

Не открываем, пока не скажет Алекс. Перед открытием: ребейз на свежий `main`, повтор проверок, поиск чужого PR о том же. От PR про отмену переименования и про лимит очереди не зависит, с обеими ветками сливается без конфликтов.

Проверки сделаны на коммите 7f174ecf.

**Title:** `fix(agents): don't count a line of the user's refactoring as the agent's`

**Description:**

```markdown
Follow-up to #13655.

## What and why

With **Review edits in the editor** on, a refactoring made while an agent was working could end up among the agent's changes. Undo then removed the user's line too.

The review queue takes the edits that documents report once, then reads the files. If a refactoring reported its edit and wrote the file in between, the queue saw the new text, did not know whose it was and gave it to the agent. Now, after reading a file, the queue looks for reported edits it has not taken yet and compares with the text from before them.

Repeated runs showed the opposite case too: the queue knew of the edit, but the file was not written yet, so the old text (or an empty file) passed for a new change of the agent's. A file is now left alone until its document has saved the edit.

## How it was verified

- Bug fix, new test `agent_review_a_refactoring_during_a_turn_is_the_users` in `crates/ide-host/tests/integration/agent_review.rs`: a refactoring changes a line in 200 files with an agent's change waiting, while the files are read again and again. On `main` it failed 25 of 25 runs, with the user's line among the agent's in 11 to 25 files in the runs I looked at. Here it passed 60 of 60, 3 at a time.
- `cargo test -p ide-host --test integration agent_review`: 76 passed, 1 failed. `agent_review_commit_of_a_filtered_file_accepts_the_users_only` fails there on `main` too: Git on that machine is set up not to run filter programs while comparing files.
- `cargo test -p ide-agent --lib`: 1239 passed, 0 failed, 6 ignored.
- `cargo fmt --all --check` and `cargo clippy -p ide-agent -p ide-host --all-targets -- -D warnings` are clean.
- Not run: the whole workspace, macOS and Windows, the app with a real agent.
- No visible change.

## Review focus

- `State::unwritten`: a file is skipped from the IDE's edit until its document is saved, reloaded or closed.
- Not fixed here: undo and redo of a refactoring write closed files without telling the queue, so while an agent works that text can still be counted as the agent's.

🤖 Generated with [Claude Code](https://claude.com/claude-code)
```
