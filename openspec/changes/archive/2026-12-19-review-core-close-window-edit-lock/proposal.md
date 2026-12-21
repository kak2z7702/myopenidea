# Закрытие окна может повесить главный поток, пока применяется рефакторинг

Тип — стабильность (зависание UI). Нашли при статическом ревью снимка main. Путь блокировки подтверждён по коду; сколько на практике держится блокировка, не измеряли.

## Проблема

1. Пользователь запускает большой рефакторинг: Rename по многим файлам, Move или многофайловую правку агента. Поток блокирующего пула входит в `apply_workspace_edit_as` (`crates/ide-workspace/src/documents/workspace_edit.rs:468-480`) и держит мьютекс `operations`, пока читает и пишет все файлы. `prepare_workspace_edit` (`workspace_edit.rs:356-361`) так же держит его на время снятия отпечатков файлов.
2. Пользователь закрывает последнее окно этого проекта. Tauri доставляет `WindowEvent::Destroyed` на главном потоке (`src-tauri/src/lib.rs:328-366`), обработчик вызывает `state.close_project_with` (`src-tauri/src/state.rs:217-222`), дальше `Host::close_project_detached_with` (`crates/ide-host/src/lib.rs:564`) и `begin_close` (`lib.rs:588-701`).
3. Документация `begin_close` прямо говорит, что вызывающий может быть UI-потоком и блокироваться нельзя (`lib.rs:585-587`). Тяжёлую работу функция и правда отдаёт в `spawn_project_shutdown` (`lib.rs:737`).
4. Здесь расходится: `project.documents.clear_workspace_edit_history()` вызывается прямо в `begin_close` (`lib.rs:667`), а она первым делом берёт тот же `operations.lock()` (`workspace_edit.rs:1015-1018`). Главный поток ждёт, пока рефакторинг закончится, и все окна на это время замирают. На сетевом диске или с тысячами файлов это секунды.

Где именно проблема: `begin_close` на главном потоке ждёт мьютекс, который держит идущий рефакторинг.

## Что меняем

- Переносим `clear_workspace_edit_history()` в поток `spawn_project_shutdown`: проект к этому моменту уже отсоединён от окна (`retired`).
- Запасной вариант: `try_lock`, а если мьютекс занят — откладываем очистку в поток завершения.

## Не меняется

- Порядок остановки остальных частей проекта в `begin_close`.
- Очистка истории правок при выходе (`clear_workspace_edit_history_on_exit`, `lib.rs:906`).
- Что очищается: одноразовые снимки удаляются, каталоги восстановления после неудачного отката остаются.

## Критерий проверки

- Тест: другой поток держит `operations` (или применяется большая правка через медленную фейковую ФС), а `Host::close_project_detached` возвращается быстро, например за 50 мс.
- Вручную не проверяли и не измеряли.

## Открытые вопросы

- Не мешает ли перенос очистки новому проекту, открытому в том же окне сразу после закрытия? По коду документы старого проекта свои, но мы это не проверяли.
- Что будет с рефакторингом, который ещё идёт, когда проект закрыт, — отдельный вопрос, его не разбирали.

## Текст для GitHub issue

Title: Closing a window can freeze the main thread while a workspace edit is being applied

**Summary**

`begin_close` is documented as safe to call on the UI thread, but it calls `clear_workspace_edit_history()` inline, which takes the same `operations` mutex that `apply_workspace_edit_as` and `prepare_workspace_edit` hold for the whole multi-file edit. Closing the last window of a project during a large refactoring freezes all windows until the edit finishes. Lock path confirmed by code; hold times not measured, not reproduced.

**Mechanism**

1. A large refactoring (Rename, Move, an agent's multi-file edit) runs `apply_workspace_edit_as` on a blocking-pool thread, holding `operations` for the whole apply (`crates/ide-workspace/src/documents/workspace_edit.rs:468-480`; `prepare_workspace_edit` does the same, `:356-361`).
2. The user closes the project's last window. `WindowEvent::Destroyed` runs on the main thread (`src-tauri/src/lib.rs:328-366`) and calls `close_project_with` (`src-tauri/src/state.rs:217-222`), then `Host::close_project_detached_with` (`crates/ide-host/src/lib.rs:564`) and `begin_close` (`lib.rs:588-701`).
3. `begin_close` says the caller may be the UI thread and must not block (`lib.rs:585-587`), and moves heavy work to `spawn_project_shutdown` (`lib.rs:737`).
4. But `project.documents.clear_workspace_edit_history()` (`lib.rs:667`) is called inline and takes `operations.lock()` (`workspace_edit.rs:1015-1018`), so the main thread waits for the edit to finish.

**Expected vs actual**

- Expected: closing a window returns immediately.
- Actual: it can wait for an in-flight workspace edit; all windows freeze meanwhile.

**Proposed fix**

- Move `clear_workspace_edit_history()` into the `spawn_project_shutdown` thread (the project is already detached), or use `try_lock` and defer to that thread when the lock is busy.

**How to verify**

- Test: hold `operations` from another thread (or apply a large edit through a slow fake FS) and assert `Host::close_project_detached` returns within e.g. 50 ms.
- Not measured or reproduced manually yet.

## Решение

- Решение: берём
- Приоритет: P0, сложность S
- Что поправить в proposal перед apply: перенести очистку истории в существующий поток `work.retired` (`lib.rs:764–770`) перед `drop(project)`. Тест: возврат из закрытия при заведомо удерживаемом мьютексе и последующая очистка. При повторном открытии пересекающегося корня уже есть `wait_detached_closes_for`.
- Порядок и зависимости: `crates/ide-host/src/lib.rs`, исправлять сразу, параллельно с остальными безопасно (участки разные; общий файл при экспорте модуля диагностики из `review-core-remote-diagnostics-coalescing`). Независимо и раньше переработки блокировок в `review-editor-save-blocks-all-edits`. С `review-editor-minor-fixes` согласовать порядок захвата блокировок. Первая волна.
- Не проверено: длительность зависания и все сценарии завершения активной правки.
