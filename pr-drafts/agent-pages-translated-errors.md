<!-- Not opened yet -->

# fix(agents): show errors of the agent pages in the interface language

## What and why

The Skills, Rules & Memory and Agent Plugins pages in Settings › Agents, and their dialogs, showed every error in English, whatever the interface language. #16166 fixed the same on the MCP page; this is the follow-up you asked for there.

The pages now translate an error when they show it, with the hook from #16166, renamed to `useAgentErrorText` because four pages use it. The reason why an agent can't take a plugin, in the list of target agents, is translated too. 96 texts were missing and are added in English, Chinese and Russian. What a server, a parser or the system says itself stays as it came.

## How it was verified

- To reproduce on `main`: set the interface language to Russian or Chinese, open Settings › Agents › Skills › **Install Skill…**, enter `acme/skills@` and press **Fetch**.
- New tests, in Russian: a skill list that doesn't load, a refused repository, a failed download with curl's own words, a rule with a wrong name, a marketplace without plugins, and an agent that can't take a plugin.
- The tests under `src/features/agents` and `src/platform`, the type check, oxlint and knip pass.
- In the desktop app on Linux, in Russian: wrong skill repository addresses, a download that GitHub refused, wrong rule names, a folder without a plugin, and the list of target agents for a local plugin. Not tried on macOS or Windows.

|                | Before                                                                                                                                                          | After                                                                                                                                                         |
| -------------- | --------------------------------------------------------------------------------------------------------------------------------------------------------------- | ------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| Skills         | ![Before: the error in the dialog is in English](https://raw.githubusercontent.com/kak2z7702/myopenidea/pr-assets/agent-pages-errors/before-skills.png)         | ![After: the error in the dialog is in Russian](https://raw.githubusercontent.com/kak2z7702/myopenidea/pr-assets/agent-pages-errors/after-skills.png)         |
| Rules & Memory | ![Before: the error in the dialog is in English](https://raw.githubusercontent.com/kak2z7702/myopenidea/pr-assets/agent-pages-errors/before-rule.png)           | ![After: the error in the dialog is in Russian](https://raw.githubusercontent.com/kak2z7702/myopenidea/pr-assets/agent-pages-errors/after-rule.png)           |
| Agent Plugins  | ![Before: the reasons in the agent list are in English](https://raw.githubusercontent.com/kak2z7702/myopenidea/pr-assets/agent-pages-errors/before-plugins.png) | ![After: the reasons in the agent list are in Russian](https://raw.githubusercontent.com/kak2z7702/myopenidea/pr-assets/agent-pages-errors/after-plugins.png) |

## Review focus

- "skill" and "plugin" are filled in by the backend, so nine of the texts are not spelled out in the source. They are listed in `BUILT_AT_RUNTIME` of `textCatalog.test.ts`.
- Still in English: the warnings of the static security scan and of invalid skills, rules and plugins, and errors that need a malformed answer from GitHub.

🤖 Generated with [Claude Code](https://claude.com/claude-code)
