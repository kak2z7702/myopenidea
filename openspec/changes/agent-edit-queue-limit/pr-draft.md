# Черновик PR

Открыт 27 декабря: https://github.com/l0ng-ai/openidea/pull/14355 (ветка `fix/agent-edit-queue-limit` на d9a3065f2, от `upstream/main` c4ea8e60a). Описание в PR чуть поправлено: про `gen:bindings` сказано, что его запускали до переноса на свежий main.

**Title:** `fix(agents): limit the total size of the edit review queue`

**Description:**

```markdown
## What and why

Follow-up to #13655. The queue of agent edits waiting for Keep or Undo had a limit per file but none in total, and all of it is held in memory and gone through on each save. Its texts, before and after the agent, now take up at most 64 MiB, the limit the memory of undone hunks beside it already has.

A file there is no room for isn't marked, and a notification says so once per turn. Files already waiting are never dropped. The file stays out until the turn ends even if you make room: by then the text before the agent isn't certain, and Undo would restore the wrong one.

## How it was verified

- [x] Bug fix: `agent_review_queue_has_a_total_size` with a stand-in agent that changes 72 MiB of text. On main all 12 files are queued; here 10 are, and the two without room stay out after Keep, another edit and a rename in the IDE. The next turn compares the file with how it found it.
- [x] Visible UI: the new notification, Islands Light and Islands Dark, on Linux

  <img alt="notification-light" src="https://raw.githubusercontent.com/kak2z7702/myopenidea/pr-assets/agent-edit-queue-limit/edit-queue-limit/notification-light.png" width="420"> <img alt="notification-dark" src="https://raw.githubusercontent.com/kak2z7702/myopenidea/pr-assets/agent-edit-queue-limit/edit-queue-limit/notification-dark.png" width="420">

- [x] Performance: writing a queue again with nothing new in it takes 34 ms at 64 MiB, 21 ms of it with the queue locked; at 256 MiB it was 112 ms and 47 ms, at 1 GiB 385 ms and 173 ms (debug build, same machine)
- [x] Settings / persisted data: a queue saved over the limit by the previous version comes back whole; nothing new joins it until there is room. The format is unchanged
- [x] Backend / IPC: `pnpm gen:bindings` run before that rebase, and `src/bindings.ts` merged cleanly; the `review` event has an optional `leftOut`, which an older client ignores
- `cargo test -p ide-agent --lib`: 1245 passed; `cargo test -p ide-host --test integration agent_review`: 77 passed. `agent_review_commit_of_a_filtered_file_accepts_the_users_only` times out here now and then, with and without this change (3 of 8 runs with it, 4 of 8 on main before #14336)
- `cargo clippy -p ide-agent -p ide-host --all-targets -- -D warnings`, `cargo fmt --all --check`: clean
- `vitest run src/features/agents`: 2210 passed and `pnpm knip`: pass, both before rebasing onto current main; after it, the suites of the changed files, 390 passed. `pnpm typecheck`, `lint`, `format:check`: pass
- Not covered: macOS and Windows, a real agent, a remote project

## Review focus

- 64 MiB is my choice, in one constant (`review/files.rs`).
- The limit is checked as a file enters. One already waiting can still grow, up to 8 MiB a side as before, and take the queue past it.
- The queue is still written whole on each save. That work now has a bound, so I left it.

🤖 Generated with [Claude Code](https://claude.com/claude-code)
```

## Чего не проверяли

- macOS, Windows, настоящий агент, удалённый проект.
- Снимки сделаны до переноса на свежий main. Код уведомления при переносе не менялся.
- `pnpm e2e`: в облаке нельзя поставить браузер для Playwright. `pnpm gen:bindings` запускали до переноса, после него `src/bindings.ts` слился сам и проходит проверку типов.
- Clippy и тесты гоняли для `ide-agent` и `ide-host`, не для всего workspace.
