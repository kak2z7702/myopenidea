<!-- Branch fix/mcp-page-translated-errors; not opened -->

# fix(agents): show the MCP page's errors in the interface language

## What and why

Settings › Agents › MCP › External Servers showed every error in English, whatever the interface language: a failed sign-in, a failed connection test, an error while adding a server or browsing the registry. Some of them, such as "Project is in Restricted Mode…", already had translations that were never used.

The page now translates its errors when it shows them. 45 texts were missing and are added in English, Chinese and Russian. What a server, its command or the system says itself stays as it came.

Follow-up to #15963.

| Before                                                                                                                                | After                                                                                                                               |
| ------------------------------------------------------------------------------------------------------------------------------------- | ----------------------------------------------------------------------------------------------------------------------------------- |
| ![Before: the two errors are in English](https://raw.githubusercontent.com/kak2z7702/myopenidea/pr-assets/mcp-page-errors/before.png) | ![After: the two errors are in Russian](https://raw.githubusercontent.com/kak2z7702/myopenidea/pr-assets/mcp-page-errors/after.png) |

## How it was verified

- To reproduce on `main`: set the interface language to Russian or Chinese, open an untrusted project, press **Sign In…** or **Test Connection** on a remote MCP server.
- New tests, in Russian: a refused sign-in, a command that exits at once, a command that never answers, and a server's own words, which stay unchanged.
- The tests under `src/features/agents` and `src/platform`, the type check, oxlint and knip pass.
- In the desktop app on Linux, in Russian: Restricted Mode, a server that is not running, a command that doesn't exist, a command that exits at once, broken JSON, JSON without servers, and a registry that can't be reached. Not tried on macOS or Windows.

## Review focus

The Skills, Rules & Memory and Agent Plugins pages show their errors the same way, untranslated. They are left out to keep this small.

🤖 Generated with [Claude Code](https://claude.com/claude-code)
