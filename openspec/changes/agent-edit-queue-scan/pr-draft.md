# Черновик PR

Не открываем, пока не скажет Алекс. Перед открытием: ребейз на свежий `main`, повтор проверок, поиск чужого PR о том же. Параллельно идёт задача про лимит размера очереди, она тоже меняет `review.rs`: кто откроет PR вторым, тот ребейзится.

Замер сделан чуть раньше последней правки, которая касается только выхода из IDE во время начала хода. Остальные проверки сделаны на коммите 5ecd3cb68.

**Title:** `fix(agents): don't make a save wait while the repository is read`

**Description:**

```markdown
Follow-up to #13655, the first of the three points left for separate PRs.

## What and why

With **Review edits in the editor** on, the review queue stayed locked while the repository's status was read: after each batch of changes on disk, and at the start and end of a turn. Saving a file goes through the same lock, so the save waited, longer the larger the repository.

The status is now read before the queue is locked, and the locked part only looks at the files it names. A full rescan reads the status once per turn instead of twice.

At the start of a turn, the turn first joins the queue marked as starting, then the status is read. Without that mark, a file you save in between would count as the agent's, and Undo would remove your lines.

## How it was verified

- Bug fix: `a_save_does_not_wait_for_the_repository_to_be_read` holds `git status` and saves a file meanwhile: one changed file, a full rescan and the end of a turn. `what_is_saved_while_a_turn_starts_is_the_users` does the same at the start of a turn and checks that the saved text stays yours. Both fail on `main` and pass here, also in 30 more runs, 10 at a time.
- Performance: longest save during a turn in a repository of 20,000 files, Linux, debug build, files in the disk cache, 6 rounds:

  | | main | this branch |
  | --- | --- | --- |
  | Start of a turn | 24–26 ms | under 1 ms |
  | One changed file | 16–22 ms | under 1 ms |
  | Full rescan | 26–31 ms | 1 ms or less |
  | End of a turn | 25–28 ms | 1 ms or less |

- `cargo test -p ide-agent --lib`: 1214 passed, 0 failed, 6 ignored. In repeated full runs, some of them several at once, two tests that don't use the review queue misbehaved once each: `turn_checkpoint_runs_concurrently_with_session_startup_but_completes_before_prompt` hung, and `cancellation_stops_the_running_process_tree` failed. The first passed 24 of 24 on its own. `cargo fmt --all --check` and `cargo clippy --locked -p ide-agent --all-targets -- -D warnings` are clean.
- `cargo test -p ide-host --test integration agent_review`: 75 passed, 1 failed. `agent_review_commit_of_a_filtered_file_accepts_the_users_only` passes only some of the time on the machine I used, because its Git is set up not to run filter programs while comparing files.
- Not run: the whole workspace, macOS and Windows, the app with a real agent.
- No visible change. With the option off, a turn still does no review work.

## Review focus

- `scan` gets a list that may be a moment old. It only says where to look: the texts are still read with the queue locked.
- When `HEAD` has moved, comparing the two commits still happens under the lock, and so do short Git calls about new files. They don't walk the working tree, so I left them alone.

🤖 Generated with [Claude Code](https://claude.com/claude-code)
```
