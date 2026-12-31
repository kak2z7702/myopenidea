# Черновик PR: feat(i18n): translate agents, settings, Git, run, debug and workbench screens into Russian

Открыт 31 декабря: https://github.com/l0ng-ai/openidea/pull/15896. Ветка `i18n/ru-everyday` в форке.

**Title:** `feat(i18n): translate agents, settings, Git, run, debug and workbench screens into Russian`

**Description:**

````markdown
## What and why

More than a third of the UI texts had no Russian translation, so the Russian UI mixed two languages, most of all in agents, settings and Git. This adds 4,264 entries for agents, settings, Git, run, debug and the workbench, including the inspection descriptions. It only adds lines to `text/ru.json`.

The terms are the ones from the PR that makes the existing translations consistent.

## How it was verified

- `pnpm vitest run src/platform/locales src/platform/i18n.test.ts`: all pass.
- A script compared every entry with its English text: same placeholders, line breaks and trailing `…` or `:`, valid plural syntax, no entries lost.
- Merges cleanly with my other two Russian PRs, in any order.
- In the browser build I went through all 148 settings pages in Russian and shortened the labels that didn't fit.
- Not tried: the desktop app.

| | Before and after |
| --- | --- |
| Light | ![Agent automations settings, light](https://raw.githubusercontent.com/kak2z7702/myopenidea/cb785e082a36b481d64d4d200cc68daafe07ada7/ru-i18n/everyday-automations-light.png) |
| Dark | ![Agent automations settings, dark](https://raw.githubusercontent.com/kak2z7702/myopenidea/cb785e082a36b481d64d4d200cc68daafe07ada7/ru-i18n/everyday-automations-dark.png) |
| Light | ![Git settings, light](https://raw.githubusercontent.com/kak2z7702/myopenidea/cb785e082a36b481d64d4d200cc68daafe07ada7/ru-i18n/everyday-git-light.png) |
| Dark | ![Git settings, dark](https://raw.githubusercontent.com/kak2z7702/myopenidea/cb785e082a36b481d64d4d200cc68daafe07ada7/ru-i18n/everyday-git-dark.png) |
| Light | ![Agent chat menu, light](https://raw.githubusercontent.com/kak2z7702/myopenidea/cb785e082a36b481d64d4d200cc68daafe07ada7/ru-i18n/everyday-agents-light.png) |
| Dark | ![Agent chat menu, dark](https://raw.githubusercontent.com/kak2z7702/myopenidea/cb785e082a36b481d64d4d200cc68daafe07ada7/ru-i18n/everyday-agents-dark.png) |

🤖 Generated with [Claude Code](https://claude.com/claude-code)
````
