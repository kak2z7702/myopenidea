# Черновик PR: диагностика для Claude Code

Открыт 31 декабря: https://github.com/l0ng-ai/openidea/pull/15788. Ветка `feat/claude-ide-diagnostics` в форке.

**Title:** `feat(mcp): give Claude Code in the terminal the problems of the window`

**Description:**

````markdown
## What and why

Claude Code in the terminal can now see the problems OpenIDEA shows. It asks its IDE for `getDiagnostics` before and after each edit and tells the model which problems are new. The model can also ask for a file itself. Until now OpenIDEA answered that it has no such tool.

The answer comes from the window's Problems view, after the inspection profile, like `get_file_problems` of the MCP server. This is the part you offered in #10417, a follow-up to #15731.

## How it was verified

- New test `claude_reads_the_problems_of_the_window`: one file, all files, a file without problems, and a name with a space, a `%20` and a Cyrillic letter.
- `cargo test -p ide-host --lib --test integration -- claude_ide mcp`: 384 passed. 5 tests in `mcp::vcs` failed only because `git` in my sandbox is wrapped so that it never runs a repository's filters. This change doesn't touch that code, and CI runs them.
- `cargo clippy -p ide-host --all-targets -- -D warnings` and `cargo fmt --all --check`: clean.
- In the web IDE on Linux, with Claude Code 2.1.358 and a stub model API: Claude broke a JSON file, and with the next message the model got "The following new diagnostic issues were detected: … Unexpected token (Syntax)". A direct `mcp__ide__getDiagnostics` call returned the same problem.
- Not tried: the desktop app, a real language server, macOS and Windows.

No visible change. The guide's section on Claude Code in the terminal has a new line in English and Chinese.

## Review focus

- **No waiting for a fresh analysis.** Problems that appear after Claude has asked reach the model with the next request.
- **Plain file URIs.** Claude Code writes `file://` and the path without percent-encoding, and ignores the answer if the URI doesn't match, so a file with a space or a non-Latin name would be lost. I couldn't check the form it uses on Windows.

🤖 Generated with [Claude Code](https://claude.com/claude-code)
````
