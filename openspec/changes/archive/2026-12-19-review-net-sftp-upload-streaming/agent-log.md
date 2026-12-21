# Agent log — review-net-sftp-upload-streaming

## Worktree

- Path: `.worktrees/rv-sftp-upload`
- Branch: `fix/review-sftp-upload-streaming` from `upstream/main` @ `51319a130`
- Fetched `upstream/main` (`558ae1cf8..51319a130`) before creating the worktree
- Branch and worktree did not exist. No existing `.worktrees/*` directory was modified
- `CARGO_TARGET_DIR` unset; cargo output is this worktree's `target/`

## Bug confirmed on that tree

- `SftpFs::upload` (`crates/ide-ssh/src/sftp.rs`) did `tokio::fs::read` into a `Vec<u8>` and `SftpFs::write`, which opens the destination with `sftp.create` (truncate) and then `write_all`
- `Deployment::upload` / `apply` checked `self.cancel` only before the next file and called `RemoteFs::upload` with no token
- `SftpFs::download_cancellable` created the local path with `File::create` (truncates an existing file) and `remove_file` on error, so passing the deployment token through unchanged would let Cancel delete the previous local file
- FTP upload already streams. `SftpFs::upload_new` already uses `copy_stream`. FTP download already stages beside the destination. Those paths were left as they were

## Before the fix

`cargo test -p ide-remote --test remote sftp_stream_ -- --test-threads=1`

```
test sftp_stream_cancel_download_keeps_the_local_file ... FAILED
test sftp_stream_cancel_upload_keeps_the_remote_file ... FAILED
test sftp_stream_failed_upload_leaves_no_truncated_target ... FAILED
test sftp_stream_replace_keeps_mode_and_mtime ... ok
test sftp_stream_upload_follows_a_remote_symlink ... ok

failures:

sftp_stream_cancel_download_keeps_the_local_file:
cancelled download still running after 2000 ms; local bytes 1245184, temps []

sftp_stream_cancel_upload_keeps_the_remote_file:
cancelled upload still running after 2000 ms; remote bytes 4980299, temps []

sftp_stream_failed_upload_leaves_no_truncated_target:
assertion `left == right` failed
  left: []
 right: [111, 114, 105, 103, 105, 110, 97, 108, 45, 114, 101, 109, 111, 116, 101]
```

The failed-upload assertion is the remote file: actual contents empty, expected `original-remote`. Cancel did not return within 2s, and the in-place write had already replaced the previous bytes (upload 4980299 bytes of the new payload, download 1245184 bytes). Mode and symlink checks passed on the old code: truncate keeps the mode, and `sftp.create` follows a symlink.

## Fix

- `SftpFs::upload` streams with `copy_stream` and the caller's `CancellationToken`. Bytes go to a unique `CREATE|EXCLUDE` temp name next to the resolved target. After close, `rename` replaces the target. The old target is not deleted first. On error or cancel only the temp name is removed
- Existing mode (`permissions & 0o7777`) is applied to the temp file before rename. `preserve_time` still sets mtime, and a failure to set the time is logged and does not fail the upload
- A remote symlink is followed (`lstat` + `readlink`, depth 16) so the link stays and the referent is replaced, matching `create`
- `RemoteFs::upload_cancellable` passes the token for SFTP. FTP and local uploads call the previous `upload` / `copy_file` paths. `RemoteFs::upload` uses a fresh token, so other callers get the stream and the temp replace without a new signature
- `Deployment` upload, download, and sync pass `self.cancel`. Download uses `download_cancellable` for SFTP only. FTP and local downloads still call `download`
- A `Cancelled` error stops the deployment loop and is not added to `TransferReport.errors`, same as cancel between files
- `SftpFs::download_cancellable` writes to an exclusive `.openidea-download-` temp file in the destination directory (`0o666` masked by umask on Unix, matching `File::create`). It copies the previous file's permissions and `persist`s only after close. Cancel or failure drops the temp file. A local symlink is followed so the link is not replaced or deleted

## After the fix

Same command: 5 passed, 0 failed, finished in 0.89s (each cancel returned inside the 2s limit, previous bytes/mode/mtime unchanged, no temp names left).

Then:

- `cargo test -p ide-ssh` — 66 lib tests + 28 session tests passed (1 OS-store test ignored)
- `cargo test -p ide-remote` — 76 lib + 9 local + 14 remote passed, including `uploads_compares_syncs_and_downloads`
- `cargo fmt --all`
- `cargo clippy -p ide-ssh -p ide-remote --all-targets -- -D warnings` — passed after removing a `let_and_return` in the download path. `sftp_stream_` re-run after that edit: 5 passed in 0.89s

`deploy.rs` is in `ide-remote`. Clippy used `-p ide-ssh -p ide-remote`.

## SFTP rename

The in-process server's `SSH_FXP_RENAME` is `std::fs::rename` on this Mac. That replaces an existing file. It is not the `posix-rename@openssh.com` extension, and it does not show what a server does when `SSH_FXP_RENAME` fails because the destination exists. No real OpenSSH (or other) SFTP server was tested.

If rename fails, the client removes only the temp file and returns the error. The previous target is left in place.

On Windows, `std::fs::rename` does not replace an existing file. The test server uses `MoveFileExW(MOVEFILE_REPLACE_EXISTING)` there so the same tests can replace a file. That path was not executed.

## Not verified

- Peak RSS
- A server that rejects rename-over-existing, and `posix-rename`
- Windows runtime
- FTP and local transfer behavior were not retargeted; `ide-remote` local deployment tests passed
