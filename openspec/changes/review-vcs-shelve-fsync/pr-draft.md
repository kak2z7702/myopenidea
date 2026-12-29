# Черновик PR

Открыт 29 декабря: https://github.com/l0ng-ai/openidea/pull/14741. Ветка `fix/shelf-sync-before-revert` в форке, один коммит 2be65d14 от `upstream/main` 99fed337.

**Title:** `fix(vcs): keep shelved changes when the power goes out after Shelve`

**Description:**

```markdown
## What and why

If the power goes out within about half a minute after **Shelve Changes**, the changes can be lost: the files are back at HEAD and the shelf has an empty patch. The patch was written without a sync, and the files were reverted right after it, so the revert could reach the disk first.

The patch and `shelf.json` are now synced before anything is reverted. The patch is also synced when part of a shelf is unshelved or deleted, because the rest of the shelf is rewritten then. If the sync fails, Shelve stops with the files untouched.

## How it was verified

There is no new test: a test can't cut the power, and nothing in the result differs without that. Instead I simulated the cut, before and after the change.

1. Make a filesystem in an image file, mount it through a loop device, commit a file in a new repository there, edit it, add a second file and `sync`.
2. Shelve both files with `Repo::shelve`.
3. Copy the image 0 to 45 seconds later, while it is still mounted. The copy holds only what had reached the "disk".
4. Mount the copy and unshelve its shelf entry onto a clean checkout of the same commit.

24 cuts on each filesystem. The table counts the cuts where the revert was already on disk:

| Filesystem | Changes lost on `main` | Changes lost here |
| ---------- | ---------------------- | ----------------- |
| ext4       | 16 of 18               | 0 of 18           |
| XFS        | 8 of 8                 | 0 of 8            |
| Btrfs      | 6 of 6                 | 0 of 6            |

- Unshelving one of two shelved files on XFS, cut after 35 to 45 seconds: the other file's patch was empty 9 of 9 times on `main`, 0 of 9 here.
- Shelving two small files takes 130–136 ms instead of 129 ms (median of 10, debug build).
- `cargo test -p ide-vcs --no-fail-fast`: 617 passed, all shelf tests among them. 19 tests fail in the container I used, the same 19 as on `main`.
- `cargo clippy -p ide-vcs --all-targets -- -D warnings` and `cargo fmt --all -- --check`: clean.
- No visible change when nothing goes wrong.
- Not run: macOS, Windows, a real power cut, the rest of the workspace. A shelf over several repositories and Subversion use the same `write_entry`, but I didn't simulate them separately.

## Review focus

- `ide_vfs::sync` still lets Shelve work on filesystems that have no fsync.
- Not covered: Unshelve removes the shelf entry while the restored files may not be on disk yet, so a power cut right after it can still lose them.

🤖 Generated with [Claude Code](https://claude.com/claude-code)
```
