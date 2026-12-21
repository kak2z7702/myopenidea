# Agent log: review-editor-index-reconcile-quadratic

## Worktree

- Path: `.worktrees/rv-index-reconcile`
- Branch: `fix/review-index-reconcile` from `upstream/main` @ e47eaefab

## Finding

Quadratic nested loop still present on upstream/main in `scan()` stale filter:

```rust
dirs.is_none_or(|dirs| dirs.iter().any(|dir| p.starts_with(dir)))
    || p.parent().is_some_and(|parent| shallow.iter().any(|dir| dir == parent))
```

(`crates/ide-index/src/worker.rs` ~664–669 before fix)

## Change

- Introduced `ScanStaleRoots` to precompute `HashSet` views of `trees` and `shallow`.
- Full scan (`dirs=None`), empty list, single tree (`starts_with`, same as `remove_trees`), and multiple trees (ancestor `HashSet` lookup) preserved.
- Test `reconcile_stale_filter_matches_naive_with_fewer_comparisons` checks stale-set equivalence vs naive nested-loop for four scenarios (full scan, empty trees + shallow, single tree, nested trees + shallow).
- Comparison counts (20 paths outside all removed trees, 53 reported trees): naive **1060** (`paths × trees`), optimized **100** (one ancestor walk per path, depth ~5).

## Checks

| Command                                                  | Result                |
| -------------------------------------------------------- | --------------------- |
| `cargo test -p ide-index`                                | 135 passed, 2 ignored |
| `cargo fmt --all`                                        | ok                    |
| `cargo clippy -p ide-index --all-targets -- -D warnings` | ok                    |

## Not verified

- Real-world timing on 160k-file / 2k-folder checkout burst
- Criterion bench (optional in proposal)
- GUI / Tauri runtime behaviour
