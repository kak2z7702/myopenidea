# Черновик PR: feat(i18n): translate the latest strings into Russian

Открыт 31 декабря: https://github.com/l0ng-ai/openidea/pull/15989. Ветка `i18n/ru-latest` в форке.

**Title:** `feat(i18n): translate the latest strings into Russian`

**Description:**

````markdown
## What and why

`main` gained 110 texts since the Russian translation was completed in #15897, and they showed in English. This adds them, so the Russian catalog has every text the Chinese one has. Existing translations are unchanged.

The new texts are mostly from virtual foreign keys, conversation search, bookmarks, data extractors and the new inspections.

## How it was verified

- `pnpm vitest run src/platform/locales src/platform/i18n.test.ts`: 93 passed, 10 skipped.
- A script compared every new text with its English original: placeholders, line breaks and closing punctuation match.
- `oxfmt --check` passes.
- Not checked in the running app, so a long text could be cut off in a narrow control.

🤖 Generated with [Claude Code](https://claude.com/claude-code)
````
