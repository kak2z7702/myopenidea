# Черновик issue: панель ревью в любом текстовом файле

Спека: `openspec/changes/agent-review-panel-in-any-file` (задача 1.1). Код начат 1 января по слову Alex, не дожидаясь ответа мейнтейнера. Опубликовано 1 января по слову Alex: https://github.com/l0ng-ai/openidea/issues/16169. Факты сверены с `upstream/main` `f53472d88`.

Форма: **Feature request**, метка `enhancement` ставится сама; `needs-decision` просим в тексте.

**Title:** `Agents: answer all waiting edits, and go back to the last file, from a file without its own edits`

## Problem

```markdown
With **Review edits in the editor** on, a file with nothing to answer now has a short bar while other files wait: **Next File** and "9 files with agent changes" (#15379). It tells me that edits wait, but I can do little with them from there:

- **I can't answer them.** To keep or undo everything I have to open one of the waiting files first, or find the action in Find Action.
- **There is no way back on the bar.** It has only **Next File**; **Previous File with Agent Changes** is only in Find Action.
- **Next File doesn't start at the first file.** It opens the next one by path after the file I have open. That file isn't in the queue, so I land somewhere in the middle.

There is also one thing that worries me: **Keep All Agent Changes** in Find Action keeps the whole queue at once, without asking, even when none of those edits is on screen. Keep can't be taken back.
```

## Proposed solution

```markdown
Give the short bar the same controls as the full one, without those that need a change in the open file:

`‹  9 files  ›                    Undo All   Keep All`

- **The arrows** lead to the first waiting file and to the last one, wherever the open file stands by path. **Next Agent Change**, the other moves and the count in the status bar do the same from such a file.
- **Undo All** asks first, as it does now.
- **Keep All** asks first too when the open file has no waiting edits or no text editor is active: "The agent's changes in 9 files will be kept. They are not shown here, and Keep can't be undone." The focus is on Cancel. The action itself asks, so Find Action does too.
- The arrows stay at the start of the bar, so a second click after a move can't answer an edit.
- In a narrow editor Undo All and Keep All move to the bar's menu.

The bar of a file with waiting edits stays as it is, and its Keep All still doesn't ask. There is no new setting or shortcut.
```

## Acceptance criteria

```markdown
- [ ] With edits waiting in three files and a fourth one open, the bar shows "3 files", both arrows, Undo All and Keep All
- [ ] The right arrow, Next Agent Change and the status bar count open the first waiting file; the left arrow opens the last
- [ ] Keep All there asks first: Cancel leaves everything waiting, and confirming keeps all three files
- [ ] Keep All Agent Changes from Find Action asks the same question with an agent chat open
- [ ] Keep All in a file with waiting edits doesn't ask, as today
- [ ] In a 320 px editor the arrows and the count stay visible, and Undo All and Keep All are in the menu
- [ ] With an empty queue there is no bar
```

## Alternatives and workarounds

```markdown
- **Only the arrows, without Undo All and Keep All.** Safer, but answering everything would still mean opening a waiting file or Find Action.
- **Ask on every Keep All.** One rule, but an extra step where the edits are on screen.
```

## Additional context

```markdown
This changes default behavior, so I'd like your decision. Could you label it `needs-decision`?

I left Keep and Undo off this bar in #15379 on purpose: you can't see there what you would be keeping. The question before Keep All is my answer to that.

1. Are **Undo All** and **Keep All** fine on this bar, with the question before Keep All?
2. Is it fine that **Keep All Agent Changes** from Find Action asks too when none of the edits is on screen?

I've started on this in a branch and will adjust it to your answer.

Checked in the code of `main` at f53472d8826ca431fcdcd7fa0b2aa9288ce0ae60. The short bar is not in 0.1.64 yet.
```
