Тип — фикс, спека молчала: спек на рефакторинги нет.

## Проблема

Pull Members Up и Push Members Down после «Cancel» могут всё равно применить правку к проекту. Нашли статическим чтением, не запускали.

1. Пользователь жмёт Refactor в диалоге. `submit` в `src/editor/refactor/HierarchyDialog.tsx` ставит busy и ждёт `refactorHierarchy`.
2. Пользователь жмёт Cancel или Esc. `close()` только очищает `useHierarchyDialog.request`. Отменять нечего: у `refactorHierarchy` нет `AbortSignal`, а id запроса `lspHierarchyRefactor` (`nextRequestId()` в `refactor/hierarchy.ts`, около строки 178) никто не сохраняет, поэтому `cancelRequest` по нему не вызвать.
3. Сервер отвечает. `refactorHierarchy` дальше идёт по своему коду: может показать диалог «Problems Detected» (`confirmConflicts`), потом вызывает `applyEdit` или открывает превью.
4. Проверка `getState().request !== request` в `HierarchyDialog.tsx` стоит после `await` и пропускает только `setBusy` и `close`. Саму правку она не останавливает.
5. Проблемный шаг: правка уходит в `applyWorkspaceEdit`, хотя пользователь отменил диалог.

Соседние диалоги (`ChangeSignatureDialog.tsx`, `PythonMoveDialog.tsx`, `ExtractInterfaceDialog.tsx`) держат `AbortController`, гасят его при закрытии и размонтировании и передают `signal` в `cancellable` и `applyEdit`. Диалог иерархии единственный без этого.

Где именно проблема: у `refactorHierarchy` нет сигнала отмены, и после закрытия диалога ничто не мешает ей дойти до `applyEdit`.

## Что меняем

- В `HierarchyDialogInner` держим `AbortController` в ref, гасим его в `close` и при размонтировании.
- `refactorHierarchy(..., signal)` оборачивает запрос в `cancellable(signal, ...)`, проверяет `signal.aborted` после каждого `await` и после `confirmConflicts`, передаёт `signal` в `applyEdit`. Образец — `refactor/signature.ts` (около строки 205).
- Id запроса `lspHierarchyRefactor` сохраняем, чтобы по abort уходил `cancelRequest`.
- Тест: фейковый `lspHierarchyRefactor` отвечает уже после `abort()`, `applyWorkspaceEdit` не вызывается.

## Не меняется

- Поведение диалога, если его не отменяли: проверка конфликтов, превью, применение.
- Серверная часть и типы IPC, `src/bindings.ts`.
- Остальные рефакторинг-диалоги.

## Критерий проверки

- Юнит-тест выше падает до фикса и проходит после.
- Вручную: Pull Members Up на большом Java-проекте, Cancel пока крутится спиннер, файлы остаются без изменений. Не проверяли.
- Скорость и поведение на реальном jdtls не измеряли.

## Вне объёма

- Повторный запуск действия, пока открывается диалог (`startHierarchyRefactoring`): файлы он не меняет.
- Поведение бэкенда, если часть файлов правки не записалась.
- Объединение одинаковых `confirmConflicts` и `confirmProblems`.

## Открытые вопросы

Нет. Отмена действует до отправки правки, начатая правка идёт до конца. Разбор по этапам в `design.md`.

## Решение

- Берём. Оценка: P1, сложность S (помечено как оценка).
- Зависимости: нет. Общие файлы с другими review-eb-change: нет. С `review-eb-minor-fixes` пересечение по `refactor/hierarchy.ts` (пункт про поздний слушатель abort), править лучше подряд.

## Сверка 2026-12-22

Сверяли с upstream/main 87f5a2882 чтением кода, ничего не запускали.

- Живой. Польза средняя: рефакторинг вызывают нечасто, но после Cancel правка всё равно меняет файлы проекта. Сложность S, риск низкий.
- Готовые части уже есть: `cancellable` и `applyEdit(view, edit, signal)` в `refactor/signature.ts`, `refactorHierarchy` держит собственную копию `applyEdit` без сигнала. Соседние диалоги исправили в #3734, этот пропустили.
- Во время «Problems Detected» сигнал проверяем и после ответа: если диалог закрыт, ни правки, ни превью.
- Доказательство: тест в `refactor/hierarchy.test.ts`, ответ `lspHierarchyRefactor` приходит после `abort()`, `applyWorkspaceEdit` не вызывается. Второй тест — то же для превью.

## Текст для GitHub issue

Title: Pull Members Up / Push Members Down can still apply its edit after the dialog was cancelled

Summary

If the user cancels the Pull Members Up / Push Members Down dialog while "Checking for conflicts..." is shown, the refactoring keeps running and may still apply the workspace edit (or open the preview). Found by static reading, not reproduced.

Steps / mechanism

1. The user clicks Refactor. `submit` (`src/editor/refactor/HierarchyDialog.tsx:38-52`) sets busy and awaits `refactorHierarchy`.
2. The user presses Cancel or Esc. `close()` (`HierarchyDialog.tsx:34-37`) only clears `useHierarchyDialog.request`. `refactorHierarchy` (`src/editor/refactor/hierarchy.ts`) has no `AbortSignal`, and the id of `lspHierarchyRefactor` comes from an inline `nextRequestId()`, so `cancelRequest` is never sent.
3. The server answers. `refactorHierarchy` may show the "Problems Detected" confirmation and then calls `applyEdit` (or opens the preview popup).
4. The guard at `HierarchyDialog.tsx:53` (`getState().request !== request`) runs after the await and only skips `setBusy` / `close`.

Expected vs actual

- Expected: Cancel stops the refactoring; no file changes, no confirmation popup.
- Actual: the edit can still be applied after Cancel.
- The sibling dialogs (`ChangeSignatureDialog.tsx`, `PythonMoveDialog.tsx`, `ExtractInterfaceDialog.tsx`) already abort on close.

Proposed fix

Hold an `AbortController` in `HierarchyDialogInner`, abort it on close and unmount. Pass the signal to `refactorHierarchy`, wrap the request in `cancellable(signal, ...)`, check `signal.aborted` after each await and after `confirmConflicts`, and pass it to `applyEdit` as `refactor/signature.ts` does.

How to verify

- Unit test with a fake `lspHierarchyRefactor` that resolves after `abort()`: `applyWorkspaceEdit` must not be called. It should fail before the fix.
- Manual check on a large Java project: Cancel while the spinner shows, files stay unchanged. Not run yet.
- Nothing measured; the behaviour is suspected from reading the code and has not been reproduced in the running app.
