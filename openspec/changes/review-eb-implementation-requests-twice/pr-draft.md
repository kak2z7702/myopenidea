# Черновик PR

PR открываем только по слову Алекса. Перед открытием: перенести ветку на свежий upstream/main, прогнать тесты изменённых файлов, ещё раз поискать чужой PR.

Ветка: `fix/implementation-requests-once`, коммит a8d690a52.

Title: `perf(navigation): ask for implementations once for the gutter and the lens`

```markdown
## What and why

After every edit, the inheritance gutter icons and the implementations lens each asked the language server for the implementations of the same declarations. They share a cache of answers, but both passes start 500 ms after the edit, when it is still empty, so almost every position was sent twice.

The two passes now take turns, batch by batch, and each asks only what the ones before it left missing. If the first is cancelled or fails, the second asks itself. The lens does not wait for the super methods the gutter also looks up, and it now cancels its type hierarchy requests when an edit makes its pass stale, as the gutter does.

No visible change.

## How it was verified

- New tests in `implementationLens.test.ts` with the gutter and the lens in one editor: each declaration is asked for once, whichever starts first; the lens asks itself after a cancelled or failed gutter request; a pass that waited asks nothing about text edited meanwhile; one new request after Go to Declaration; the passes take turns by batch; a stale lens pass cancels its hierarchy requests. These nine tests fail on main and pass here. A guard test checks that the lens does not wait for super methods.
- `pnpm typecheck`, `pnpm lint`, `pnpm format:check`, `pnpm knip`, `pnpm build`, `pnpm check:bundle`: pass. `pnpm vitest run src/editor/lsp src/editor/navigation`: 7063 passed. The whole `pnpm test`, in four shards on the commit before the rebase: 45700 passed, 83 skipped.
- One edit, then the real gutter and lens code against a release `openidea-server` and real language servers, on the same Linux machine. Medians of 3 (`document.ts`), 4 (`api.ts`) and 9 (`URL.java`) passes, timed from the start of the pass:

| File | Server | Positions asked | Whole pass | First lens | First gutter icon | Server CPU |
|---|---|---|---|---|---|---|
| `document.ts`, 1655 lines | vtsls | 138 → 69 | 35.1 → 28.6 s | 32.9 → 28.0 s | 15.9 → 14.2 s | 43.5 → 32.1 s |
| `api.ts`, 1463 lines | vtsls | 104 → 52 | 22.3 → 16.2 s | 22.3 → 16.2 s | 22.2 → 16.2 s | 26.3 → 20.3 s |
| Dubbo `URL.java`, 1879 lines | java-analyzer | 224 → 122 | 380 → 305 ms | 92 → 98 ms | 107 → 86 ms | 0.14 → 0.12 s |

  The first lens on `URL.java` is within the spread of the runs (83–121 ms before, 84–105 ms after).

- Results: the same icons and lenses in every pass on `URL.java`, and on `api.ts` except for one pass before the change that missed one of 36. On `document.ts` the heaviest declarations sometimes got no answer both before and after, more often before (median 8 lenses before, 10 after); the answers that did arrive were the same. Probably the 10 s limit per request: one of these declarations takes the server 4–6 s even when asked alone.
- vtsls ran with a 6 GB memory limit in all runs. With the default 3 GB, tsserver ran out of memory on `document.ts` before and after the change.

Not tested: the running app, macOS, Windows, remote projects, jdtls, rust-analyzer. The `e2e` specs were not run (no browser on that machine).

## Review focus

`fillSharedMarkers` runs `fillMarkers` twice for the gutter: inheritors in the shared queue, then super methods outside it, so the lens never waits for the latter. The order of requests within a pass is the same as before; the files for the tooltips are read in two calls instead of one.
```
