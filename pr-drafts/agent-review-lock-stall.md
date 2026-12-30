# Черновик PR: старт агента и коммит не ждут пересчёта ревью

Ветка `fix/agent-review-lock-stall` в форке, один коммит bb806399 от `upstream/main` 226ca333. Спека: `openspec/changes/agent-review-lock-stall`. Открыт 30 декабря по слову Alex: https://github.com/l0ng-ai/openidea/pull/15461. «Allow edits by maintainers» выключено. Issue на это в upstream нет.

**Title:** `fix(agents): don't make agents and commits wait for review updates`

**Description:**

```markdown
## What and why

With **Review edits in the editor** on, a new agent could stay in Starting for minutes and a commit from the IDE could hang while files kept changing on disk (a build, a checkout, several agents).

Each reported change started its own comparison with Git, and part of the Git processes ran with the review queue locked. Starting an agent, taking in its messages, a commit and a save need the same lock, so they waited for all of the comparisons in line.

Now an update only looks up under the lock what it is missing, asks Git with the queue free, in batches per commit, and then applies everything at once. Changes reported during an update are taken together by the next one.

## How it was verified

New tests, run on `main` too:

| Test | `main` | Here |
| ---- | ------ | ---- |
| A save while each Git process of an update is held (changed files, a new file, a link, another branch, an edit in the editor) | waits, fails | passes |
| A new agent, a mode change and a message while a background update is held, for each of its Git processes | agent stays in Starting, fails | passes |
| A commit from the IDE while a background update is held | waits, fails | passes |
| Git processes of a turn and a commit, 2 and 20 changed files, another update in between | 34 and 178, fails | no more than 2 apart |

Other new tests: 100 reports during an update take one more update, no report is lost as one ends or panics, an edit reported while Git runs is taken in, a file written after `diff-index` looked at it stays on review.

Measured in a temporary test on one Linux machine (debug build, 190 changed files, 300 reports in a row, two turns under way, 3 runs). The queue ends with the same 190 files.

| | `main` | Here |
| --- | --- | --- |
| A save waits | 2.1–6.5 s | up to 1.1 ms |
| A new agent gets its message | 7.8–16.0 s | 0.4–0.5 s |
| Git processes | 885–1082 | 18–24 |

- `cargo test -p ide-agent --lib`: 1274 passed. The review tests ran 10 times in a row.
- `cargo test -p ide-host --test integration`: `agent_review` 86 passed, `vcs` 100, `agent` 30. Two tests fail in my container on `main` as well, because it doesn't let Git run filter programs: `agent_review_commit_of_a_filtered_file_accepts_the_users_only` and `restricted_vcs_commands_run_no_program_of_the_repository`.
- `cargo fmt --all --check`, `cargo clippy` for `ide-agent` and the `ide-host` integration tests: clean.
- Not run: the rest of the workspace, and the desktop app with real agents.

No visible change. The expectations of the existing review tests are unchanged.

## Review focus

`State::look` in `review.rs`: a file it misses would stay out of review or lose Undo. It shares the choice of files with `scan`, a missing answer is a `debug_assert!`, and in a release build the file waits for the next update with its earlier text unknown.
```
