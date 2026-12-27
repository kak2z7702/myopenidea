# Черновик PR для Linux

Не открываем, пока Алекс не скажет. Снимки прикладываем при открытии.

**Title:** `feat(agents): show the number of waiting agent tasks on the Linux launcher icon`

**Description:**

```markdown
Part of #13781

## What and why

On Linux desktops that show a count on launcher icons, OpenIDEA's icon now shows how many agent tasks wait for you over all open projects, as the Dock icon does on macOS (#14226). It uses the launcher API that Ubuntu Dock and KDE Plasma read: a signal on the session bus.

The setting under **Settings › Appearance & Behavior › Notifications** appears only where the number can be shown: a dock that reads the API runs, and OpenIDEA's launcher entry is installed (deb and rpm packages; AppImage and Flatpak name their entries themselves).

## How it was verified

Commit `ff17c64418`, based on `main` at `679730a3e`. Ubuntu 24.04.

- `cargo test -p openidea --lib -- app_badge app_icon`: 19 passed
- `cargo clippy --locked -p openidea -p ide-host --all-targets -- -D warnings`, `cargo fmt --all --check`, `pnpm typecheck`, `pnpm lint`, `pnpm format:check`: exit 0
- `pnpm vitest run src/platform/platformInfo.test.ts src/features/agents/appBadge.test.ts` and the Notifications page tests: all passed

In the desktop app, with tasks simulated in the agents store:

| | GNOME Shell 46, Ubuntu Dock 90, Wayland | KDE Plasma 5.27.12, X11 |
| --- | --- | --- |
| 5 waiting | 5 | 5 |
| 120 waiting | 120 | 120 |
| No task waits | no number | no number |
| 3 in one window, 2 in another | 5 | not checked |
| Setting off, then on | no number, then 5 | not checked |
| Dock restarted while 7 wait | 7 again | not checked |
| App quits while tasks wait | no number | no number |
| App killed while 4 wait, then started again | not checked | 4 stays until the start, then no number |

Without a dock on the bus the number is off and the setting is not on the page.

<ubuntu-dock-5.png, ubuntu-dock-0-5-120.png, kde-plasma-5.png, kde-0-5-120.png, notifications-ubuntu.png>

**Not checked**: the installed deb and rpm packages (a debug build was used, with its launcher check turned off for the test and an `OpenIDEA.desktop` entry added by hand), Plasma 6, `pnpm e2e`, the whole workspace's tests.

## Review focus

Plasma keeps the count of an app that left the bus, Ubuntu Dock does not. The app therefore sends 0 when it exits, and its current number, also 0, when it starts, which clears one left by a crash.

🤖 Generated with [Claude Code](https://claude.com/claude-code)
```
