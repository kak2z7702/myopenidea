# Agent log: review-debug-attach-go-binary-scan

## Context

- Worktree: `/Users/alex/GolandProjects/myopenidea/.worktrees/rv-go-attach`
- Branch: `fix/review-go-attach-scan`
- Base: `upstream/main` @ `4f615490b`
- Proposal: `openspec/changes/review-debug-attach-go-binary-scan/proposal.md`

## Bug confirmation

The bug was still present on `4f615490b`. `is_go_binary` in `crates/ide-dap/src/attach.rs` opened every non-system absolute executable and scanned up to 96 MiB (`GO_SCAN_LIMIT`) in 1 MiB chunks looking for `\xff Go buildinf:`. There was no cache, so Attach to Process re-read the same files on every refresh, including once per process that shared a binary.

## Change

`is_go_binary` now:

1. Keeps the existing skip rules for system prefixes, Windows system directories, and relative paths.
2. Memory-maps the file and, when it is ELF, Mach-O (including fat), or PE, looks for the marker only in `.go.buildinfo` / `__go_buildinfo`.
3. Falls back to the previous bounded scan only when the file is not a recognised executable image, so the existing buffer-boundary fixture still classifies as Go.
4. Caches the verdict in a process-wide map keyed by path, and replaces the entry when size or mtime changes. The map is capped at 4096 entries.

Classification of java, node, python, and dotnet is unchanged. Rayon was not added.

## Tests

- Kept `detects_go_binaries_by_buildinfo` (marker on the 1 MiB buffer boundary, non-Go zeros, `/usr/bin/true`).
- Added `caches_go_binary_verdict_until_the_file_changes`.
- Added `ignores_go_magic_outside_the_buildinfo_section`: copies the native test executable, appends padding plus the Go marker. The old full-file scan would classify that file as Go; the section lookup does not.
- Added `detects_a_real_go_executable`, which builds a tiny Go program when `go` is on `PATH`.

## Verification

```
cargo test -p ide-dap
```

Run in the worktree with `CARGO_TARGET_DIR` set to that worktree's `target/`.

Result: `414 passed; 0 failed; 1 ignored` (lib), integration tests ignored as before, doc-tests empty.

`cargo fmt -p ide-dap` was run on the changed crate.

## Commit

- `ca055b9b2e5396ac7073f101fd9623408f35d1a3` — `fix(debug): detect Go attach candidates from the build-info section`
- Files: `crates/ide-dap/src/attach.rs`, `crates/ide-dap/Cargo.toml`, `Cargo.lock`
- Not pushed; no PR opened.
