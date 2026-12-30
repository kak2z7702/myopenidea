# Черновик PR: очередь ревью и Next File

Открыт 30 декабря: https://github.com/l0ng-ai/openidea/pull/15384. Ветка `feat/agent-review-queue-status` в форке, коммит 9ac85c77 и слияние с `main` 139f62bf (30 декабря, `elsewhere` рядом с `pending` после PR 15382). Снимки в ветке `pr-assets/agent-review-queue`. Спека: `openspec/changes/agent-review-queue-status`.

По CONTRIBUTING.md фичу начинают после метки `planned` на issue, а #13370 уже закрыта. Поэтому сначала issue: опубликована 30 декабря по слову Alex, https://github.com/l0ng-ai/openidea/issues/15379. PR открыт сразу по слову Alex, не дожидаясь метки.

## Issue

**Title:** `Agents: show that edits wait for review when another file or a chat is open`

```markdown
### Problem

With **Review edits in the editor** on (#13370), the marks and the bar appear only in a file that has pending edits. If I have another file or the agent chat open, nothing tells me that edits are waiting. It looks as if the agent changed nothing, or as if the review didn't work.

### Proposed solution

- **A count in the status bar**, "3 files to review", shown whatever is open while edits wait. A click goes to the next change, like **Next Agent Change**. It can be hidden like the other status bar widgets.
- **Next File in a file with nothing to answer.** While other files wait, the file has a short bar at the top with **Next File** and the number of files, as Cursor does with "Review Next File". No Keep or Undo there, and it stands where the full bar has only its arrows, so a second click can't answer an edit.

Both go away with the last pending edit. There is no new setting or shortcut, and nothing changes while the queue is empty.

### Acceptance criteria

- [ ] With edits waiting in file A and file B open, the status bar shows the number of files, and a click opens A at its first change
- [ ] The count is there with an agent chat in the editor area too
- [ ] File B has **Next File**, which opens the next waiting file at its first change
- [ ] The text on screen doesn't move when the bar comes or goes
- [ ] With an empty queue there is neither the count nor the bar

### Alternatives

Only the status bar count. It takes no room in the editor, but it is easy to miss, and it is far from the text you are reading.

I have this working on a branch and can open a PR if you agree with the direction.
```

## PR

**Title:** `feat(agents): show how many files wait for review, and lead to the next one`

**Description:**

```markdown
Closes #15379

## What and why

With **Review edits in the editor** on, an agent's pending edits showed only in the files that have them. With another file or an agent chat open, nothing said that edits were waiting.

- The status bar now shows how many files wait, whatever is open. A click goes to the next change.
- While other files wait, a file with nothing to answer has a short bar with **Next File** and that number.

Both go away with the last pending edit. There is no new setting or shortcut.

The bar would have covered the problem count in the editor's top right corner, as the review bar already did. The count now sits below any bar at the top of the editor, which also helps in HTTP, GraphQL and database console files.

## How it was verified

- New tests in `panel.test.tsx` fail with the sources of `main` and pass here. `ReviewStatus.test.tsx` covers the count and the click.
- `e2e/agentInlineReview.spec.ts` in Chromium: 31 passed. New cases: Next File and the count over three files, an agent chat in the editor area, a 320 px editor and a 420 px window, the problem count under the bar, and the text staying in place with the caret on screen, off screen and at the top of the file.
- `vitest run` on `src/features/agents`, `src/workbench` and the text catalogs: 3152 passed, 10 skipped. On `src/editor/core/cm`, the GitHub review mode and the inspection widget: 5473 passed.
- `pnpm typecheck`, `lint`, `format:check`, `knip`, `build`, `check:bundle`: no errors.
- Not run: WebKit, and the desktop app with a real agent. The screenshots are from the UI in a browser with a stubbed queue.

A file with nothing to answer:

|       | Before | After |
| ----- | ------ | ----- |
| Light | ![No sign of waiting edits, light](https://raw.githubusercontent.com/kak2z7702/myopenidea/c5bff702d8d369f3240066075e904e63bf6d9642/review-queue/before-light.png) | ![Next File bar and the count, light](https://raw.githubusercontent.com/kak2z7702/myopenidea/c5bff702d8d369f3240066075e904e63bf6d9642/review-queue/after-light.png) |
| Dark  | ![No sign of waiting edits, dark](https://raw.githubusercontent.com/kak2z7702/myopenidea/c5bff702d8d369f3240066075e904e63bf6d9642/review-queue/before-dark.png) | ![Next File bar and the count, dark](https://raw.githubusercontent.com/kak2z7702/myopenidea/c5bff702d8d369f3240066075e904e63bf6d9642/review-queue/after-dark.png) |

After a click on **Next File**:

| Light | Dark |
| ----- | ---- |
| ![The next file at its change, light](https://raw.githubusercontent.com/kak2z7702/myopenidea/c5bff702d8d369f3240066075e904e63bf6d9642/review-queue/clicked-light.png) | ![The next file at its change, dark](https://raw.githubusercontent.com/kak2z7702/myopenidea/c5bff702d8d369f3240066075e904e63bf6d9642/review-queue/clicked-dark.png) |

An agent chat, and a 640 px window:

|       | Before | After |
| ----- | ------ | ----- |
| Chat, light | ![Agent chat before, light](https://raw.githubusercontent.com/kak2z7702/myopenidea/c5bff702d8d369f3240066075e904e63bf6d9642/review-queue/chat-before-light.png) | ![Agent chat after, light](https://raw.githubusercontent.com/kak2z7702/myopenidea/c5bff702d8d369f3240066075e904e63bf6d9642/review-queue/chat-after-light.png) |
| Chat, dark | ![Agent chat before, dark](https://raw.githubusercontent.com/kak2z7702/myopenidea/c5bff702d8d369f3240066075e904e63bf6d9642/review-queue/chat-before-dark.png) | ![Agent chat after, dark](https://raw.githubusercontent.com/kak2z7702/myopenidea/c5bff702d8d369f3240066075e904e63bf6d9642/review-queue/chat-after-dark.png) |
| Narrow, light | ![Narrow window before, light](https://raw.githubusercontent.com/kak2z7702/myopenidea/c5bff702d8d369f3240066075e904e63bf6d9642/review-queue/narrow-before-light.png) | ![Narrow window after, light](https://raw.githubusercontent.com/kak2z7702/myopenidea/c5bff702d8d369f3240066075e904e63bf6d9642/review-queue/narrow-after-light.png) |
| Narrow, dark | ![Narrow window before, dark](https://raw.githubusercontent.com/kak2z7702/myopenidea/c5bff702d8d369f3240066075e904e63bf6d9642/review-queue/narrow-before-dark.png) | ![Narrow window after, dark](https://raw.githubusercontent.com/kak2z7702/myopenidea/c5bff702d8d369f3240066075e904e63bf6d9642/review-queue/narrow-after-dark.png) |

## Review focus

`holdingCaretLine` in `hunks.ts`: with the caret off screen it now holds the text on screen, which also applies when marks in a reviewed file come and go.
```
