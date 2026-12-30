# Дополнение к PR 14820

Тот же фикс уже открыт с аккаунта Алекса: https://github.com/l0ng-ai/openidea/pull/14820 (ветка `perf/usages-lens-pass-delay`, коммит 54accb1f). Второй PR не открываем, `pr-draft.md` не используем.

Дополнение: один коммит 8fcb0e58 поверх 54accb1f, ветка `perf/usages-lens-pass-delay-followup` в форке. Отправлено в PR 2026-12-29 в 14:41 по Каиру по слову Алекса, описание PR заменено текстом ниже.

- Сохранение файла больше не сокращает ожидание. Сейчас в 14820 правка и Cmd+S снова запускают медленный подсчёт через 0,9 с.
- Короткий подсчёт только прокрученных строк больше не сокращает ожидание.
- Прокрутка после правки снова ждёт 0,9 с, как и написано в тексте 14820. Сейчас она ждёт дольше.

Проверка: четыре новых теста, три из них падают на коде 14820. Пять тестов самого 14820 проходят. Замер в тексте сделан 29 декабря на самом 8fcb0e58, сравнивали с main acebdac3; `openidea-server` собран из main того же утра (2b2847d3).

## Текст PR 14820 после дополнения

Заголовок не меняется.

```markdown
## What and why

After any edit, the usages CodeLens waited a fixed 900 ms and then asked the language server for every visible declaration again. On a large Rust workspace that keeps rust-analyzer busy for seconds, and the first completion after a short typing pause is late. After an edit in this editor, the next pass now waits as long as the last one took, at least 900 ms and at most 10 s. Fast servers keep the 900 ms delay. The old count stays on screen until the new one arrives.

## How it was verified

- New tests in `codeLens.test.ts`: the delay follows the last pass, stops at 10 s, grows after a cancelled pass, and shrinks again after a quick one; saving the file or counting only scrolled-in lines does not shorten it; a scroll, a settings change and another document's edit are handled as before. `pnpm vitest run src/editor/lsp`: 6726 passed.
- `pnpm typecheck`, `pnpm lint`, `pnpm format:check`, `pnpm knip`: pass.
- Before (main, acebdac3) and after (this branch, 8fcb0e58) with the real lens code, a real `openidea-server` and rust-analyzer 1.100.1, on the same 4-core Linux machine. The file is OpenIDEA's own `crates/ide-core/src/text.rs` with 12 lenses on screen; one pass takes about 31 s there. Each step types one letter, asks for completion at once, deletes the letter and pauses. Median and range of 10 completions per cell, before and after alternating:

| Pause | Completion on main | Here | With the usages lens off |
|---|---|---|---|
| 2 s | 559 ms (519–699) | 169 ms (157–268) | 159 ms (151–248) |
| 6 s | 885 ms (756–989) | 164 ms (157–180) | 161 ms (155–173) |

- Left alone after an edit, the 12 lenses show the same counts as on main, in both rounds. Here the pass starts 10 s after the edit instead of 0.9 s.

A pause longer than the wait still starts a pass, and the completion after it is as late as on main. Not tested: the running app, macOS, Windows, `e2e`, other slow language servers.

## Review focus

The longer delay applies only after an edit in the same editor. Until it ends, background events (a file changed on disk, another document's edit, a server refresh) don't start the pass earlier; otherwise saving right after typing would bring back the 900 ms. Counts are still dropped on every `Text` change; they are not carried across a `ChangeSet`.

First commit made with [Grok Build](https://cursor.com). Second commit and this description:

🤖 Generated with [Claude Code](https://claude.com/claude-code)
```
