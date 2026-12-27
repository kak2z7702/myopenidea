# Черновик PR

Открыт 27 декабря: https://github.com/l0ng-ai/openidea/pull/14309 (ветка на 0a878031a). Снимки: ветка `pr-assets/agent-changes-base` в форке. В описании PR вместо списка снимков стоят ссылки на них, и отдельно сказано, какие проверки были до переноса на свежий main.

Ветка: `fix/agent-changes-uncommitted-base` в форке, перенесена на `upstream/main` 679730a3e. Алекс сказал открыть 27 декабря.

**Title:** `fix(agents): leave lines changed before a task out of its changes`

**Description:**

```markdown
## What and why

**Whole Task** compared every file with the commit. In a file you had edited or created without committing before the task, your own lines counted as the agent's: `+216` for a one-line edit, with the whole file shown as new. Such a file is now compared with the copy saved as the task started, the one a rollback already puts back.

A file of yours that the task deleted or put back as committed is now among the changed files and can be rolled back; before, a deleted one was at most under **Recorded edits**, with nothing to roll back. When there is no saved copy, the file has no line counts and its diff says why.

## How it was verified

- [x] Bug fix: `cargo test -p ide-agent whole_task_`. On main the first five new tests fail, for example `[("mine.md", Added, 216, 0)]` instead of `[("mine.md", Modified, 1, 1)]`; here all pass, for LF and CRLF.
- [x] Visible UI, before (main) and after side by side, same task and window size, Islands Light and Islands Dark: the summary, the diff, a deleted file, a file without a saved copy, that file in a narrow window
      <1-summary-light.png, 1-summary-dark.png, 2-diff-light.png, 2-diff-dark.png, 3-deleted-file-light.png, 3-deleted-file-dark.png, 4-no-copy-light.png, 4-no-copy-dark.png, 5-no-copy-narrow-dark.png>
- [x] Rolling back the deleted file in the app brings back its text and takes it off the list
      <6-rollback-dialog.png, 7-rolled-back.png>
- [x] Settings / persisted data: the tasks in the screenshots were made by a build of main and opened by a build of this branch; the format is unchanged
- [x] Backend / IPC: no types changed; `src/bindings.ts` differs in comments only
- [x] Performance: listing 200 changed files among 1000 untracked ones of 10 KB took 107 ms before and 126 ms after (median of 15, debug build)
- `cargo test -p ide-agent --lib`: 1211 passed, three of them on their own: two timing tests that are flaky here under load, and a Subversion test that relies on file permissions, run as a normal user; `cargo test -p ide-host --lib automation`: 3 passed
- `cargo clippy -p ide-agent --all-targets -- -D warnings`, `cargo fmt --all --check`: clean
- `pnpm vitest run`: 44986 passed before the rebase; after it, the suites of the changed files, 560 passed. `pnpm typecheck`, `pnpm lint`, `pnpm format:check`, `pnpm knip`, `vite build`, `pnpm check:bundle`: pass

## Review focus

- A file committed during the task and changed again is compared with the task's start, not with the commit, so the diff matches what a rollback restores.
- In a project with nested repositories, a tracked file put back to its commit is still not listed under Whole Task; Last Turn shows it.

🤖 Generated with [Claude Code](https://claude.com/claude-code)
```

## Снимки

Лежат в общей папке проекта, `openidea-agent-changes`, в репозиторий не кладём. Сняты в облаке на Linux (Xvfb): отладочная сборка `main` 6d0957926 и ветки a8ca724b5, агент подставной, правит файлы по сценарию. Слева до, справа после.

## Что вышло иначе, чем в спеке

- `base_text` для переименованного файла ищет старый путь: `git mv` файла с правками пользователя показывает слева его текст на старте.
- Файл, который Git счёл переименованным из удалённого пользователем до задачи, показан добавленным: на старте того файла уже не было.
- Файлов из `before` в одном списке сравниваем не больше 256, остальные без чисел. Это предел `compare_turn`, как в Last Turn.

## Чего не проверяли

- `pnpm e2e`: в облаке нельзя поставить браузер для Playwright.
- Приложение на macOS и Windows, задача с настоящим агентом.
- `cargo nextest run --workspace` и clippy всего workspace: гоняли только `ide-agent` и автоматизации `ide-host`.
- Тест `a_background_task_ending_during_the_turns_save_keeps_the_session_for_its_report` под нагрузкой иногда виснет и на `main` (7 из 288 запусков, с фиксом 11 из 288), поэтому его запускали отдельно. Правка его не касается: Git в нём не участвует.
