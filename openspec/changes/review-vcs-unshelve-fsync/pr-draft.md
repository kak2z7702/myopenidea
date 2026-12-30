# Черновик PR

Открыт 29 декабря: https://github.com/l0ng-ai/openidea/pull/14776. Ветка `fix/unshelve-sync-before-delete` в форке, один коммит dd705e75 от `upstream/main` 2b2847d3.

**Title:** `fix(vcs): keep unshelved changes when the power goes out after Unshelve`

**Description:**

```markdown
## What and why

If the power goes out within about half a minute after **Unshelve**, the changes can be lost: the restored files are empty and the shelf entry is gone. The files were restored without a sync and the entry was removed right after that, so the removal could reach the disk first.

The restored files are now synced before their entry is removed. The same goes for changes that a merge, checkout or similar operation puts on the shelf and brings back by itself. If the sync fails, the entry stays on the shelf.

This is the other half of #14741, which covers Shelve. The two merge cleanly in either order.

## How it was verified

There is no new test: a test can't cut the power, and nothing in the result differs without that. As in #14741, I simulated the cut, before and after the change.

1. Make a filesystem in an image file, mount it through a loop device, commit a file in a new repository there, edit it and add a second file.
2. Shelve both files with the `vcs_shelve` command and `sync`, then unshelve them with `vcs_unshelve`, removing them from the shelf.
3. Copy the image 0 to 45 seconds later, while it is still mounted. The copy holds only what had reached the "disk".
4. Mount the copy and look for the changes in the files and on the shelf.

24 cuts on each filesystem. The table counts the cuts where the shelf entry was already gone:

| Filesystem | Changes lost on `main` | Changes lost here |
| ---------- | ---------------------- | ----------------- |
| ext4       | 15 of 18               | 0 of 16           |
| XFS        | 6 of 6                 | 0 of 6            |
| Btrfs      | 6 of 6                 | 0 of 6            |

- The same with `vcs_merge` and uncommitted changes that go through the automatic shelf, 24 cuts on each filesystem: lost in 15 (ext4), 6 (XFS) and 6 (Btrfs) on `main`, 0 here.
- Time of `vcs_unshelve`, median of 5, debug build: 2 files 12 → 13 ms, 100 files 35 → 51 ms, 1000 files 219 → 370 ms. That disk is mounted without write barriers, so a real one will add more, see below.
- `cargo test -p ide-vcs -p ide-svn --no-fail-fast`: 865 passed. 22 tests fail in the container I used, the same 22 as on `main`. The shelf and Subversion tests of `ide-host`: 44 passed.
- `cargo clippy -p ide-vcs --all-targets -- -D warnings`, `cargo clippy -p ide-host --lib -- -D warnings` and `cargo fmt --all -- --check`: clean.
- No visible change when nothing goes wrong.
- Not run: macOS, Windows, a real power cut, the rest of the workspace. Subversion goes through the same code, but I didn't simulate it separately.

## Review focus

- The cost on a big shelf: every restored file is synced, about two disk flushes per file on ext4 (2072 for 1000 files). On a slow disk, unshelving hundreds of files will take noticeably longer.
- Unshelving only some of the files also rewrites the rest of the shelf entry, and that write is synced in #14741, not here.
- Not covered: the same operations when they keep the changes in a Git stash instead of the shelf.

🤖 Generated with [Claude Code](https://claude.com/claude-code)
```
