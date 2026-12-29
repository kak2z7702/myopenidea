# Текст PR

Не открываем: тот же фикс уже в PR 14820, см. pr-14820-addition.md.

Ветка: `fix/usages-lens-pass-cost-delay`, коммит 2304ea84.

Title: `perf(editor): wait longer to recount usages where counting is slow`

```markdown
## What and why

On a large Rust workspace, the first completion after a short typing pause is late. 0.9 s after every edit the usages lens asks rust-analyzer again for the references of every declaration on screen. That takes it many seconds, and the next completion waits for part of that work.

After an edit, the next pass in that editor now waits as long as the last one took: never less than the 0.9 s it waits today, and never more than 10 s. Where counting is fast, nothing changes. Where it is slow, the count catches up later, and until then the old number stays on screen, as it does today while a pass runs.

## How it was verified

- New tests in `codeLens.test.ts`: a 4 s pass puts the next one off by 4 s, a 30 s pass by 10 s, a quick pass leaves it at 900 ms; the pause also grows after a pass that an edit cut short, and shrinks again after a quick one; saving the file does not end it early; a scroll, a settings change and an edit in another document work as before. Six of the eight fail on main and pass here, the other two check what must not change.
- `pnpm typecheck`, `pnpm lint`, `pnpm format:check`, `pnpm knip`, `pnpm build`, `pnpm check:bundle`: pass. `pnpm vitest run src/editor/lsp`: 6725 passed. `pnpm vitest run src/editor/core/cm`: 5224 passed.
- Before and after with the real lens code, a real `openidea-server` and rust-analyzer 1.100.1, on the same 4-core Linux machine. The project is OpenIDEA itself, the file is `crates/ide-core/src/text.rs` with 12 lenses on screen, and one pass takes about 31 s there. Each step types one letter, asks for completion at once, deletes the letter and pauses. 16 completions per cell, before and after alternating:

| Pause | Completion on main | Here | With the usages lens off | Reference requests, main → here | rust-analyzer CPU, main → here |
|---|---|---|---|---|---|
| 2 s | 573 ms (450–645) | 184 ms (175–299) | 179 ms (164–288) | 64 → 0 | 73 → 7 s |
| 6 s | 932 ms (844–1084) | 183 ms (163–267) | 176 ms (163–258) | 64 → 0 | 263 → 7 s |

  Median and range; requests and CPU are for all 16 steps.

- Left alone after an edit, the lenses show the same 12 counts as on main in every run. On this machine the pass starts 10 s after the edit instead of 0.9 s.

A pause longer than the wait still starts a pass, and the completion after it is as late as on main.

Not tested: the running app, macOS, Windows, the `e2e` specs, the rest of `pnpm test`, other slow language servers.

## Review focus

The wait only holds back passes after an edit in the same editor. Until it ends, background events (a file changed on disk, an edit in another document, a server refresh) don't start the pass earlier. Otherwise saving right after typing would bring back the old 0.9 s. Scrolling and settings changes do end it.
```
