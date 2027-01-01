<!-- Branch fix/agent-review-stale-hunks in the fork, commit 500351366 on upstream f53472d88. Not opened: waits for Alex. -->

# fix(agents): clear review highlights of a tab whose file left the queue

## What and why

With **Review edits in the editor** on, a tab that hadn't been looked at for a while could keep the review highlight and a bar reading "0 of 0 Files" after Keep All. Keep All and Keep File there did nothing.

The editor keeps the views of eight hidden tabs. Older ones have only their state, with the review's hunks in it, and nothing that follows the queue. Shown again, such a tab asked for its hunks only if its file was still queued, so nobody removed the old ones. The same happened after Undo All or a commit.

Now a new view always compares the hunks it got with the queue.

## How it was verified

- [x] Bug fix, three new tests in `editor.test.ts` with a real `EditorSlot` whose view was released:

  | Test                                                   | `main`                    | Here   |
  | ------------------------------------------------------ | ------------------------- | ------ |
  | The file left the queue meanwhile                      | the old hunk stays, fails | passes |
  | Another file waits, the option is off                  | the old hunk stays, fails | passes |
  | The file left the queue and came back with other hunks | passes                    | passes |

- [x] New scenario in `e2e/agentInlineReview.spec.ts`: a queued file, ten more tabs, Keep All in the last one, back to the first. Fails on `main`, passes here. The whole spec: 36 passed in Chromium. WebKit not run, its Playwright build can't be downloaded in my container.
- [x] Visible UI, in the desktop app on Linux (WebKitGTK). A scripted ACP agent edited two files, then: open the first one, open nine more, Keep All from the last one, go back to the first.

  | Before                                                                                                                                                                             | After                                                                                                                                                       |
  | ---------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- | ----------------------------------------------------------------------------------------------------------------------------------------------------------- |
  | ![Before, Islands Light: the highlight and a bar reading 0 of 0 Files](https://raw.githubusercontent.com/kak2z7702/myopenidea/pr-assets/agent-review-stale-hunks/before-light.png) | ![After, Islands Light: no highlight and no bar](https://raw.githubusercontent.com/kak2z7702/myopenidea/pr-assets/agent-review-stale-hunks/after-light.png) |
  | ![Before, Islands Dark: the highlight and a bar reading 0 of 0 Files](https://raw.githubusercontent.com/kak2z7702/myopenidea/pr-assets/agent-review-stale-hunks/before-dark.png)   | ![After, Islands Dark: no highlight and no bar](https://raw.githubusercontent.com/kak2z7702/myopenidea/pr-assets/agent-review-stale-hunks/after-dark.png)   |

- In the app as well: a file that is still queued shows its hunks again after its view was released, with Undo and Keep File working; the same file in two editor groups; the option off while another file waits (only the Next File bar); a commit instead of Keep All; an editor 329 px wide.
- `pnpm vitest run src/features/agents/review`: 91 passed. `pnpm vitest run`: 53781 passed, 79 skipped.
- `pnpm typecheck`, `pnpm lint`, `pnpm format:check`, `pnpm knip`, `pnpm build`, `pnpm check:bundle`: pass.
- Not tried: macOS, Windows, and Claude Code or another real agent.

## Review focus

The old bar is still there for a frame or two when the tab comes back, until the hunks are compared 30 ms later, as for any change of the queue. If another change is above the screen, the line at the caret shifts when its marks go; Keep All in a visible editor does the same today, so I left that alone.

🤖 Generated with [Claude Code](https://claude.com/claude-code)
