# Черновик PR

Ветка: `fix/agent-changes-uncommitted-base` в форке, от `upstream/main` 6d0957926. Не открываем, пока Алекс не скажет. Перед открытием перенести на свежий `main` и добавить снимки (план ниже).

**Title:** `fix(agents): leave lines changed before a task out of its changes`

**Description:**

```markdown
## What and why

**Whole Task** compared every file with the commit. In a file you had edited or created without committing before the task, your own lines counted as the agent's: `+216` for a one-line edit, with the whole file shown as new. Such a file is now compared with the copy saved as the task started, the one a rollback already puts back.

A file of yours that the task deleted or put back as committed is now listed and can be rolled back. When there is no saved copy, the file has no line counts and its diff says why.

## How it was verified

- [x] Bug fix: `cargo test -p ide-agent whole_task_`. On main the first five new tests fail, for example `[("mine.md", Added, 216, 0)]` instead of `[("mine.md", Modified, 1, 1)]`; here all pass, for LF and CRLF.
- [ ] Visible UI: the summary, the Changes tab and the diff before / after, Islands Light and Islands Dark; the explanation in place of the diff, also in a narrow window
      <screenshots>
- [x] Backend / IPC: no types changed; `src/bindings.ts` differs in comments only
- [x] Performance: listing 200 changed files among 1000 untracked ones of 10 KB took 107 ms before and 126 ms after (median of 15, debug build)
- `cargo test -p ide-agent --lib`: 1208 passed, plus 1 run on its own; `cargo test -p ide-host --lib automation`: 3 passed
- `cargo clippy -p ide-agent --all-targets -- -D warnings`, `cargo fmt --all --check`: clean
- `pnpm vitest run` (in four shards): 44986 passed; `pnpm typecheck`, `pnpm lint`, `pnpm format:check`, `pnpm knip`, `vite build`, `pnpm check:bundle`: pass

## Review focus

- A file committed during the task and changed again is compared with the task's start, not with the commit, so the diff matches what a rollback restores.
- In a project with nested repositories, a tracked file put back to its commit is still not listed under Whole Task; Last Turn shows it.

🤖 Generated with [Claude Code](https://claude.com/claude-code)
```

## Что снять на Mac

Снимки «до» с `main`, «после» с ветки, одно состояние и размер окна. Задача в самом проекте, не в worktree.

1. Создать `mine.md` на 216 строк, не коммитить. Попросить агента заменить одну строку. Снять сводку под лентой, вкладку Changes и diff: до +216 и весь файл новый, после +1 −1.
2. Создать `lost.txt`, не коммитить. Попросить агента удалить его. После: файл в списке, Rollback возвращает текст.
3. Создать файл больше 8 МБ, не коммитить. Попросить агента дописать строку. После: файл без чисел, вместо diff объяснение. Снять и в узком окне.
4. Повторить снимки 1 и 3 в Islands Dark.

## Что вышло иначе, чем в спеке

- `base_text` для переименованного файла ищет старый путь: `git mv` файла с правками пользователя показывает слева его текст на старте.
- Файл, который Git счёл переименованным из удалённого пользователем до задачи, показан добавленным: на старте того файла уже не было.
- Файлов из `before` в одном списке сравниваем не больше 256, остальные без чисел. Это предел `compare_turn`, как в Last Turn.

## Чего не проверяли

- Живое приложение, снимки и `pnpm e2e`: в облаке нельзя поставить браузер для Playwright. macOS и Windows тоже.
- `cargo nextest run --workspace` и clippy всего workspace: гоняли только `ide-agent` и автоматизации `ide-host`.
- Тест `a_background_task_ending_during_the_turns_save_keeps_the_session_for_its_report` под нагрузкой иногда виснет и на `main` (7 из 288 запусков, с фиксом 11 из 288), поэтому его запускали отдельно. Правка его не касается: Git в нём не участвует.
