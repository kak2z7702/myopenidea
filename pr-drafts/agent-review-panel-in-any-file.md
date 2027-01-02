# Черновик PR: панель ревью в любом текстовом файле

Issue: https://github.com/l0ng-ai/openidea/issues/16169 (опубликовано 1 января по слову Alex, 2 января l0ng-ai согласился и поставил `planned`). Ветка `feat/agent-review-panel-in-any-file` в форке, коммит 2e88332c, `main` ef96b1ad влит 2 января. Снимки в ветке `pr-assets/review-any-file`. Спека: `openspec/changes/agent-review-panel-in-any-file`. Открыт 2 января по слову Alex: https://github.com/l0ng-ai/openidea/pull/16217. «Allow edits by maintainers» выключено.

**Title:** `feat(agents): answer the whole review queue from a file without changes`

**Description:**

````markdown
Closes #16169

## What and why

While other files wait for review, a file without changes of its own had only **Next File** and a count on its bar. There was no way back, and no way to answer the queue without opening one of its files.

- The bar now has both arrows with the number of files between them, **Undo All** and **Keep All**. In a narrow editor the two answers are in its menu.
- From a file outside the queue, every move leads to the first or the last waiting file: the arrows, the shortcuts and the count in the status bar. Before, they went to the neighbour by path.
- **Keep All** asks first when no change is on screen, also from Find Action, because Keep can't be undone. In a file with waiting changes it still doesn't ask.
- When the answer makes the bar go away, the focus goes to the editor instead of getting lost.

This changes default behavior, as agreed in #16169.

## How it was verified

- `navigation.test.ts`: the four new cases for a file outside the queue fail with the sources of `main` and pass here. A new case also checks that **Keep File** still opens the next file by path.
- `keep.test.ts` (new) and `panel.test.tsx`: when Keep All asks, Cancel, a file the agent edits while the question is open, one file and several, the buttons, the focus.
- `playwright test e2e/agentInlineReview.spec.ts` in Chromium: 41 passed. New cases: both ends of the queue by button, shortcut and status bar; a second click at the same place answers nothing; the question from the bar and with an agent chat open; the focus after Cancel, Keep All and Undo All; the bar in English, Russian and Chinese in editors 900, 600, 481 and 320 px wide.
- `vitest run src/features/agents src/platform`: 4628 passed, 12 skipped.
- `pnpm typecheck`, `oxlint`, `oxfmt --check`, `knip`, `pnpm build`: no errors.
- Not run: WebKit, and the desktop app with a real agent. The screenshots are from the UI in a browser with a stubbed queue.

A file without changes, three others wait:

|             | Before | After |
| ----------- | ------ | ----- |
| Light       | ![Before, light](https://raw.githubusercontent.com/kak2z7702/myopenidea/ef012c6250a54c2ea911f9aa2da39b70f4850a2e/review-any-file/before-900-light.png) | ![After, light](https://raw.githubusercontent.com/kak2z7702/myopenidea/ef012c6250a54c2ea911f9aa2da39b70f4850a2e/review-any-file/after-900-light.png) |
| Dark        | ![Before, dark](https://raw.githubusercontent.com/kak2z7702/myopenidea/ef012c6250a54c2ea911f9aa2da39b70f4850a2e/review-any-file/before-900-dark.png) | ![After, dark](https://raw.githubusercontent.com/kak2z7702/myopenidea/ef012c6250a54c2ea911f9aa2da39b70f4850a2e/review-any-file/after-900-dark.png) |
| 320 px, light | ![Narrow before, light](https://raw.githubusercontent.com/kak2z7702/myopenidea/ef012c6250a54c2ea911f9aa2da39b70f4850a2e/review-any-file/before-320-light.png) | ![Narrow after, light](https://raw.githubusercontent.com/kak2z7702/myopenidea/ef012c6250a54c2ea911f9aa2da39b70f4850a2e/review-any-file/after-320-light.png) |
| 320 px, dark | ![Narrow before, dark](https://raw.githubusercontent.com/kak2z7702/myopenidea/ef012c6250a54c2ea911f9aa2da39b70f4850a2e/review-any-file/before-320-dark.png) | ![Narrow after, dark](https://raw.githubusercontent.com/kak2z7702/myopenidea/ef012c6250a54c2ea911f9aa2da39b70f4850a2e/review-any-file/after-320-dark.png) |

Keep All by keyboard:

| Step | Light | Dark |
| ---- | ----- | ---- |
| 1. Tab to **Keep All** | ![Focus on Keep All, light](https://raw.githubusercontent.com/kak2z7702/myopenidea/ef012c6250a54c2ea911f9aa2da39b70f4850a2e/review-any-file/1-focus-on-keep-all-light.png) | ![Focus on Keep All, dark](https://raw.githubusercontent.com/kak2z7702/myopenidea/ef012c6250a54c2ea911f9aa2da39b70f4850a2e/review-any-file/1-focus-on-keep-all-dark.png) |
| 2. Enter: the question, with the focus on Cancel | ![Question, light](https://raw.githubusercontent.com/kak2z7702/myopenidea/ef012c6250a54c2ea911f9aa2da39b70f4850a2e/review-any-file/2-question-focus-on-cancel-light.png) | ![Question, dark](https://raw.githubusercontent.com/kak2z7702/myopenidea/ef012c6250a54c2ea911f9aa2da39b70f4850a2e/review-any-file/2-question-focus-on-cancel-dark.png) |
| 3. Escape: nothing is kept, the focus is back | ![After Escape, light](https://raw.githubusercontent.com/kak2z7702/myopenidea/ef012c6250a54c2ea911f9aa2da39b70f4850a2e/review-any-file/3-escape-back-on-the-button-light.png) | ![After Escape, dark](https://raw.githubusercontent.com/kak2z7702/myopenidea/ef012c6250a54c2ea911f9aa2da39b70f4850a2e/review-any-file/3-escape-back-on-the-button-dark.png) |
| 4. Enter, Tab, Enter: all kept, the focus is in the editor | ![Kept, light](https://raw.githubusercontent.com/kak2z7702/myopenidea/ef012c6250a54c2ea911f9aa2da39b70f4850a2e/review-any-file/4-kept-focus-in-the-editor-light.png) | ![Kept, dark](https://raw.githubusercontent.com/kak2z7702/myopenidea/ef012c6250a54c2ea911f9aa2da39b70f4850a2e/review-any-file/4-kept-focus-in-the-editor-dark.png) |

## Review focus

`keepAll` in `keep.ts` decides when to ask. The button on this bar always asks: with two editor groups, the active one can be another editor that does show changes.

🤖 Generated with [Claude Code](https://claude.com/claude-code)
````
