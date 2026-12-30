# Черновик PR

Открыт 29 декабря: https://github.com/l0ng-ai/openidea/pull/14759. Ветка `fix/hermes-config-failed-write` в форке, один коммит 0d115945 от `upstream/main` 2b2847d3.

**Title:** `fix(agents): keep Hermes's config.yaml whole when changing its memory setting fails`

**Description:**

```markdown
## What and why

Turning Hermes's memory on or off could damage the user's `~/.hermes/config.yaml` (or a profile's). The file was emptied and written again, so a full disk left it cut short. A file that is not valid UTF-8 was treated as empty: the switch worked, and everything except the `memory` block was gone.

The file is now saved with `ide_vfs::save_file`, as the editor does: a copy is made next to it first and goes back if the write fails. A file that cannot be read is left alone, and the user sees the error.

## How it was verified

- Two new tests in `crates/ide-agent/src/memory.rs`, both fail on `main` and pass here, 30 of 30 runs: `a_failed_write_leaves_the_hermes_config_as_it_was` (runs the write in a process with a file size limit; Unix only) and `a_hermes_config_that_is_not_utf8_is_not_replaced`.
- A full disk, not in the repository: a full 64 KiB tmpfs with a 24 KiB `config.yaml`, 300 runs. On `main` the file was cut short all 300 times. Here it was unchanged all 300 times.
- `cargo test -p ide-agent`: 1257 passed. `cargo clippy -p ide-agent --all-targets -- -D warnings` and `cargo fmt --all -- --check`: clean.
- No visible change when the write succeeds: the text written is the same, and a missing file is still created.
- Not run: the rest of the workspace, macOS and Windows.

## Review focus

- If another program takes the free space during the write itself, the old text may not fit back. The full copy then stays next to the file and the error names it, as in the editor.
- A `config.yaml` that is a link to a missing file now gives an error. Before, the missing file was created.
- #14686 changes other lines of the same file in the same way. The two don't conflict.

🤖 Generated with [Claude Code](https://claude.com/claude-code)
```
