# Черновик PR

Открыт 29 декабря: https://github.com/l0ng-ai/openidea/pull/14752. Ветка `fix/pg-console-roll-back-after-error` в форке, один коммит 9598c13d от `upstream/main` 99fed337.

**Title:** `fix(database): enable Roll Back after a failed statement in a manual PostgreSQL console`

**Description:**

```markdown
Closes #14714

## What and why

In Tx: Manual, **Roll Back** and **Commit** are now enabled after a statement fails in a PostgreSQL console. Before, when nothing had been written yet, both stayed disabled while the server refused every next statement with `25P02`, and the only way out was to switch to Tx: Auto.

A failed statement leaves PostgreSQL's transaction open but aborted. The console was marked as holding a transaction only after a statement that succeeded and wasn't a plain read. An error from the server now marks it too, and so does a failed **Explain Plan**, which runs in the same transaction. Errors without an SQLSTATE, such as "no free transaction slot", don't: no transaction was opened. Other databases don't abort the transaction, so nothing changes for them.

## How it was verified

- New tests in `results-view.test.tsx`: a failed first statement and a failed Explain Plan enable Roll Back in that console only, and rolling back disables it again. Both fail on `main`. The same file checks that Tx: Auto, MySQL and an error without an SQLSTATE stay as they were.
- PostgreSQL 16, through `DbManager`: `select * from public.no_such_table` fails with `[42P01]`, the next `select 1` with `[25P02]`, and after the call behind Roll Back `select 1` works.
- `vitest run src/features/database`: 1970 passed. `pnpm typecheck`, and `oxlint` and `oxfmt --check` on the changed files: clean.
- Not run: the app itself, so no screenshots. The two buttons only change from disabled to enabled.

## Review focus

- Switching such a console to Tx: Auto now asks to commit or roll back first, as it does after a write.
- Commit is enabled too, as after a failed write. PostgreSQL rolls an aborted transaction back on `COMMIT`, while Output says "Transaction committed". That was already so when a write came before the failed statement; this PR doesn't change the text.

🤖 Generated with [Claude Code](https://claude.com/claude-code)
```
