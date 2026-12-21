# review-java-generated-sources-scan

## Worktree

- Path: `.worktrees/rv-java-generated`
- Branch: `fix/review-java-generated-scan` from `upstream/main` @ `4bf760a84`
- Commit: `97b847d5c` `fix(java): avoid rescanning the repository for generated sources`
- Not pushed. No pull request.

## What the code did before the fix

On `upstream/main` in this worktree, `generated::scan` always called `collect_modules`, which walked every directory under the server root (depth up to 16), skipping only hidden names, `node_modules`, `target`, and the module build dir. `src`, `vendor`, and similar trees were visited. Each module then re-read its POM and parent POMs through `build_dir`.

`java_import_ready` (`ServiceReady`) and `java_projects_updated` (`ProjectStatus`) both call `sync_generated_sources`, which runs `generated::scan` in `spawn_blocking`. After a Maven build, `sync_maven_generated_sources` calls `sync_generated_sources` again, so the same walk repeats.

For one running jdtls there is one walk per event. A second walk exists only when `notify_generated_sources` finds a running Java server that does not import Maven itself; then `generated::java_files` calls `collect_modules` again. If that server list is empty, `notify_generated_sources` returns before walking.

The scan did not already avoid walking the whole repository on ready, project update, and Maven build, so the cache fix was applied.

## Before

`cargo test -p ide-lsp --lib jdtls::generated::tests::a_repeated_scan_does_not_walk_the_tree_when_poms_are_unchanged -- --nocapture` after adding the test and the walk counter, before the cache:

```
running 1 test
test jdtls::generated::tests::a_repeated_scan_does_not_walk_the_tree_when_poms_are_unchanged ... FAILED

failures:
    jdtls::generated::tests::a_repeated_scan_does_not_walk_the_tree_when_poms_are_unchanged

test result: FAILED. 0 passed; 1 failed; 0 ignored; 0 measured; 351 filtered out; finished in 0.05s

thread 'jdtls::generated::tests::a_repeated_scan_does_not_walk_the_tree_when_poms_are_unchanged' panicked at crates/ide-lsp/src/jdtls/generated.rs:513:9:
assertion `left == right` failed: repeated scan walked the tree again
  left: 164
 right: 82
```

The first scan visited 82 directories. The second scan visited the same tree again (total 164).

## Change

`generated.rs` caches the Maven module list, each module build directory, and POM mtimes (module POM plus parent chain). A later `scan` reuses that list when the POM mtimes are unchanged, and still looks under each build dir for generated sources. The walk skips a module's `src` and its known build dir. `java_files` reuses the same cache; if the first walk found no Maven modules, the second walk is skipped. A later `scan` still rediscovers modules if a POM appears after a non-Maven walk. `jdtls.rs` is unchanged: ready, project update, and Maven build still call the same entry points.

No `read_dir` timing measurement was run. `language_smoke` was not run.

## After

| Command                                                | Result                                                          |
| ------------------------------------------------------ | --------------------------------------------------------------- |
| `cargo test -p ide-lsp --lib jdtls::generated::tests`  | 7 passed, including the repeated-scan test                      |
| `cargo test -p ide-lsp`                                | lib: 350 passed, 2 ignored; integration: 355 passed, 40 ignored |
| `cargo fmt --all`                                      | ok                                                              |
| `cargo clippy -p ide-lsp --all-targets -- -D warnings` | ok                                                              |

The repeated scan still finds the protobuf/grpc generated roots and does not walk the module tree again when POMs are unchanged.
