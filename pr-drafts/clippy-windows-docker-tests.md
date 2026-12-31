# fix(sdk): build the Docker probe tests cleanly on Windows

- Branch: `fix/clippy-windows-docker-tests`
- PR: https://github.com/l0ng-ai/openidea/pull/15988 (opened Dec 31, 2026)

## What and why

The Rust (windows-latest) job fails on `main` at `cargo clippy --workspace --all-targets -- -D warnings`: `ide-sdk` (lib test) has six unused-code errors ([run 52965994606](https://github.com/l0ng-ai/openidea/actions/runs/52965994606/job/164091854450)). The job stops there, so no Rust test runs on Windows.

The tests in `docker.rs` (#12192) use a fake `docker` shell script, so those parts are `#[cfg(unix)]`. Their imports, lock and three helpers were not, and on Windows nothing uses them. They are now `#[cfg(unix)]` too.

## How it was verified

No visible change. Only test code changes, and the same tests run as before on each system.

- `cargo clippy --target x86_64-pc-windows-gnu -p ide-sdk --all-targets -- -D warnings`: the same six errors on `main`, none here.
- `cargo clippy --target x86_64-pc-windows-gnu --workspace --all-targets --keep-going -- -D warnings`: passes, so no other crate has a Windows clippy error behind this one.
- On Linux: `cargo clippy -p ide-sdk --all-targets -- -D warnings` and `cargo fmt --all --check` pass, and so do the 3 `docker::` tests.

I cross-checked from Linux with the GNU target. The MSVC target that CI uses and the Windows test run are left to CI.

🤖 Generated with [Claude Code](https://claude.com/claude-code)
