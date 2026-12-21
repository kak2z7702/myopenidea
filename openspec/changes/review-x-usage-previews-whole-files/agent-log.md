# Agent log: review-x-usage-previews-whole-files

## 2026-12-19

- Created worktree `.worktrees/rv-usage-previews` on branch `fix/review-usage-previews` from `upstream/main` (`08cd76e6a`).
- Confirmed the bug is still present on that checkout:
  - `src/editor/lsp/files.ts` `readManyFileLines` still calls `commands.fsReadTexts` and splits each full file with `text.split(/\r\n?|\n/)`.
  - `crates/ide-host/src/ops/fs.rs` `fs_read_texts` still returns `Vec<Option<String>>` of complete file contents.
  - `src/features/code-insight/usages.ts` still reads whole files through `readManyFileLines` (contributed usages, partial-result cache `fromDisk` keyed by path, final result, `showUsageResults`).
  - `src/editor/lsp/overriddenReferences.ts` and `src/features/analysis/makeStatic.ts` still call `readManyFileLines`.
  - `src/editor/lsp/navigation.ts` `locationItems` still uses `readManyFileLines`; per the Решение this path stays on whole-file reads because `enclosingType` looks at up to 2000 previous lines.
- `fs_create_file` is already async and uses `host.blocking`; left unchanged.
- Added `usageReads.test.ts` case `reads only the usage lines, not whole files`. Before the fix: `pnpm vitest run src/features/code-insight/usageReads.test.ts` failed that case (`fsReadTexts` called with `["/p/A.java", "/p/B.java"]`); 12 other cases passed.
- Added `fs_read_file_lines` (`FileLinesQuery`: path + 0-based lines). Prefers unsaved buffer via `Project::text_of`, cancellable, returns only requested lines. `navigation.ts` / gutters / inheritance graph still use whole-file reads.
- `readLinesAt` on the frontend; usages, overridden references, and Make Static switched to it. Partial-result cache is keyed by path and line; failed reads are retried; virtual documents and open editors keep previous behaviour.
- After the fix: `cargo test -p ide-host --lib ops::fs::tests::fs_read_file_lines_returns_requested_lines_only -- --exact` passed. Focused vitest: 7 files, 99 tests passed. `pnpm typecheck` passed. `cargo fmt --all` done. `cargo clippy -p ide-host --all-targets -- -D warnings` passed.
- `pnpm gen:bindings` updated `src/bindings.ts` and `src-tauri/tests/commands.snap`.
- Committed `b20c1249ce91180faa6f0d8d2c38d3764cedfdcf` on `fix/review-usage-previews`. Not pushed; no PR. Agent log not committed.
