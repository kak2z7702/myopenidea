# Черновик первого PR

Не открываем, пока Алекс не проверит на Mac и не скажет. Пустые места заполняем из `test-macos-results.md`.

**Title:** `feat(agents): show the number of waiting agent tasks on the Dock icon`

**Description:**

```markdown
Part of #13781

## What and why

The badge on the Agents icon is only visible while OpenIDEA is on screen. On macOS the Dock icon now shows how many agent tasks wait for you (they need input, were interrupted or have an unread reply), over all open projects. Windows report task ids, so a task listed in two windows counts once. The number can be turned off under **Settings › Appearance & Behavior › Notifications**.

Windows and Linux follow in separate PRs. The setting is hidden there until then.

## How it was verified

- [ ] Visible UI: the Dock icon without a number, with 5 and with 99+
      <dock-none.png, dock-5.png, dock-99plus.png, dock-and-agents.png>
- [ ] Visible UI: Settings › Notifications before / after, Islands Light, Islands Dark and the narrow window
      <notifications-before-light.png, notifications-after-light.png, notifications-before-dark.png, notifications-after-dark.png, notifications-after-narrow.png>
- [ ] Interaction on macOS: two project windows, closing a project, a window and the last window, page reload, setting off and on
      <versions and results>
- [ ] Settings: a settings file without the new key keeps working and shows the number; a project's settings can't change it (`the_number_on_the_app_icon_is_a_user_setting`)
- `cargo test -p openidea app_badge`: 4 passed
- `pnpm vitest run src/features/agents/appBadge.test.ts`: 7 passed
- <the rest of the commands from the Mac run>

## Review focus

The number is set on the application's Dock tile, not on a window, so it can be cleared after the last window closes.

🤖 Generated with [Claude Code](https://claude.com/claude-code)
```
