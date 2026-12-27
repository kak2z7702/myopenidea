# Черновик PR для Windows

Не открываем, пока Алекс не скажет. Снимки в ветке `pr-assets/taskbar-badge`.

**Title:** `feat(agents): show the number of waiting agent tasks on the Windows taskbar`

**Description:**

```markdown
Part of #13781

## What and why

On Windows, the taskbar button of every OpenIDEA window now shows how many agent tasks wait for you over all open projects, as the Dock icon does on macOS (#14226) and the launcher icon on Linux (#14303). As agreed in the issue, every window shows the total, so a combined button is right whichever window changed last. More than nine tasks show as 9+; screen readers get the exact number.

## How it was verified

Commit `3867848250`, on a GitHub Actions `windows-latest` machine: Windows Server 2025 (24H2), which has the Windows 11 taskbar.

- `cargo test --locked -p openidea --lib app_badge`: 7 passed
- `cargo clippy --locked -p openidea --all-targets -- -D warnings`: exit 0

In the desktop app (debug build), with tasks simulated in the agents store:

| | Taskbar buttons |
| --- | --- |
| No task waits | no number |
| 2 in one window, 3 in another | 5 on both |
| Buttons combined, each of three windows changed in turn | the total each time |
| 1 to 9, 10, 120 waiting | 1 to 9, 9+, 9+ |
| A window or Settings opened while 5 wait | 5 on the new button |
| Two projects as tabs, switched and detached | the total stays |
| Explorer restarted while 5 wait | 5 again on every button |
| Window closed, project closed, page reloaded | their tasks leave the number |
| Setting off, then on | no number, then 5 |
| Minimized, restored, another virtual desktop and back | 5 stays |
| Light and dark taskbar, custom app icon, 100 to 175 % | readable |

UI Automation reads "5 agent tasks waiting for you" from the button, and nothing once no task waits.

<taskbar-5-windows.png, taskbar-0-1-9-120.png, taskbar-combined.png, taskbar-light-dark-own-icon.png, taskbar-setting-off-on.png, notifications-windows.png>

**Not checked**: a Windows 11 desktop, a real agent, Narrator itself, several monitors with different scales, small taskbar buttons, `pnpm e2e`. After a change of the display scale the picture is slightly blurred until the number changes.

## Review focus

Explorer drops the picture when it restarts or a hidden tab is shown again, so each window sets it again on `TaskbarButtonCreated`.

🤖 Generated with [Claude Code](https://claude.com/claude-code)
```
