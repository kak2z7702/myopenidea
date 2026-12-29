# Черновик PR

Открыт 29 декабря: https://github.com/l0ng-ai/openidea/pull/14686. Ветка `fix/agents-md-failed-write` в форке, один коммит c27e9c71 от `upstream/main` 9dc93f64.

**Title:** `fix(agents): keep AGENTS.md whole when adding to it fails`

**Description:**

```markdown
## What and why

Adding an instruction, or promoting a memory note, could damage the user's `AGENTS.md` (the project's or `~/.codex/AGENTS.md`). `create_memory` and `promote_memory` emptied the file and then wrote it again, so when the disk was full the user saw an error and the file was left cut short.

Both now use `ide_vfs::save_file`, as the editor does: a copy is made next to the file first and goes back if the write fails.

## How it was verified

- New test `a_failed_write_leaves_agents_md_as_it_was` in `crates/ide-agent/src/memory.rs`: fails on `main`, passes here, 30 of 30 runs. It runs the writes in a process with a file size limit, for the project's file, the one in `~/.codex` and a promoted note. Both files stay as they were, no copy is left behind, and the note is not deleted.
- A full disk, not in the repository: a 64 KiB tmpfs with a 40 KiB `AGENTS.md` while another thread takes the free space, 300 runs of `create_memory`. On `main` the file was cut short 299 times and empty once. Here it was unchanged all 300 times.
- `cargo test -p ide-agent`: 1253 passed. `cargo clippy -p ide-agent --all-targets -- -D warnings` and `cargo fmt --all -- --check`: clean.
- No visible change when the write succeeds: the added text is the same, and the note is still removed only after the write.
- Not run: the rest of the workspace, macOS and Windows. The new test is Unix only.

## Review focus

- `save_file` rather than `write_atomic`: the file is the user's own, so it keeps its hard links and ACLs, and a read-only one is still refused.
- An `AGENTS.md` that is a link to a missing file now gives an error. Before, the missing file was created.

🤖 Generated with [Claude Code](https://claude.com/claude-code)
```
