# Черновик PR: feat(i18n): complete the Russian translation

Открыт 31 декабря: https://github.com/l0ng-ai/openidea/pull/15897. Ветка `i18n/ru-rest` в форке.

**Title:** `feat(i18n): complete the Russian translation`

**Description:**

````markdown
## What and why

Adds the 2,807 Russian texts that were still missing outside the everyday screens: the editor and its quick fixes, databases, the HTTP client, build tools, .NET, plugins, containers and remote development. It only adds lines to `text/ru.json`.

With the PR for agents, settings, Git, run and debug, every text that has a Chinese translation has a Russian one.

## How it was verified

- `pnpm vitest run src/platform/locales src/platform/i18n.test.ts`: all pass.
- A script compared every entry with its English text: same placeholders, line breaks and trailing `…` or `:`, valid plural syntax, no entries lost.
- Merges cleanly with my other two Russian PRs, in any order.
- Checked the database actions in the browser build.
- Not tried: the desktop app.

| | Before and after |
| --- | --- |
| Light | ![Database actions in the keymap, light](https://raw.githubusercontent.com/kak2z7702/myopenidea/cb785e082a36b481d64d4d200cc68daafe07ada7/ru-i18n/rest-database-light.png) |
| Dark | ![Database actions in the keymap, dark](https://raw.githubusercontent.com/kak2z7702/myopenidea/cb785e082a36b481d64d4d200cc68daafe07ada7/ru-i18n/rest-database-dark.png) |

🤖 Generated with [Claude Code](https://claude.com/claude-code)
````
