# Черновик PR: выделение закрытого файла

Открыт 31 декабря: https://github.com/l0ng-ai/openidea/pull/15784. Ветка `fix/claude-ide-closed-file` в форке.

**Title:** `fix(mcp): take a closed file's selection back from Claude Code`

**Description:**

````markdown
## What and why

After the last open file was closed, Claude Code in the terminal still had the text selected in it, and added that text to the user's next message. Claude Code keeps a selection until it gets another one, and nothing was sent when no editor was left.

The window now sends an empty selection once the file is closed. While the file stays open, so does its selection, even with another kind of tab in front, such as the diff of Claude's own edit.

This is one of the two gaps I mentioned in #10417.

## How it was verified

- New test `a_closed_file_takes_its_selection_along`: fails without the fix, passes here. It covers both orders in which the window's two reports can arrive.
- `cargo test -p ide-host --lib --test integration -- claude_ide mcp`: 384 passed. 5 tests in `mcp::vcs` failed only because `git` in my sandbox is wrapped so that it never runs a repository's filters. This change doesn't touch that code, and CI runs them.
- `cargo clippy -p ide-host --all-targets -- -D warnings` and `cargo fmt --all --check`: clean.
- In the web IDE on Linux, with Claude Code 2.1.358 and a stub model API: open a file, select all, close the tab, send a message. Before, the request had "The user selected the lines 1 to 3 from …/a.txt" and the text. After, it has neither. With another file still open, Claude gets that file.
- Not tried: the desktop app, macOS and Windows.

No visible change.

## Review focus

The empty `filePath` is what makes Claude Code forget. With `selection: null` it kept the old text, and with a path it takes that file for the open one.

🤖 Generated with [Claude Code](https://claude.com/claude-code)
````
