Независим от трёх change'ей с `commands.snap` и может идти в любое время. Лучше применить до переработки блокировок `Documents` из `review-editor-save-blocks-all-edits`. Отдельный коммит на своей ветке. Файлы: `crates/ide-host/src/lib.rs`.

## 1. Тест, падающий до фикса (crate ide-host)

- [x] 1.1 Выбрать способ удержать `operations` в тесте (design.md, раздел «Тесты»). Если нужен тестовый крючок в `ide-workspace`, остановиться и спросить пользователя. Проверка: способ записан в `agent-log.md` или вопросе пользователю.
- [x] 1.2 Добавить в `crates/ide-host/tests/integration/close_project.rs` тест: `operations` занят другим потоком, `close_project_detached("main")` возвращается, не дожидаясь, после отпускания очистка выполняется и документы освобождены. Проверка: `cargo test -p ide-host --test integration close_project`, тест падает до фикса (вызов не возвращается до таймаута) и проходит после.

## 2. Фикс (crate ide-host)

- [x] 2.1 Убрать `project.documents.clear_workspace_edit_history()` из `begin_close` и вызвать её в потоке `retired` в `spawn_project_shutdown` перед `drop(project)`. Проверка: тест из 1.2 проходит, `closing_a_project_frees_its_documents` проходит.
- [x] 2.2 Проверить в `shutdown_notebooks_on_exit_with`, что выход ждёт потоки из `closing` и что делает при таймауте; если очистка может не успеть, описать в отчёте и спросить. Проверка: тест выхода в `close_project.rs` проходит, вывод записан в отчёт.

## 3. Проверка

- [x] 3.1 Прогнать crate целиком. Проверка: `cargo test -p ide-host` без падений; если менялся `ide-workspace`, то и `cargo test -p ide-workspace`.
- [x] 3.2 Прогнать `cargo fmt --all`, затем один раз `cargo clippy -p ide-host --all-targets -- -D warnings` (и `-p ide-workspace`, если менялся). Проверка: без замечаний.
- [x] 3.3 Вручную: большой Rename и закрытие окна во время его применения. Не измеряли; если не проверяли, записать «не проверяли». Результат: не проверяли.

Точка остановки: после группы 3 остановиться, показать diff по файлам и ответ по пункту 2.2, ждать ответа. Коммит после ответа.

## 4. Завершение

- [x] 4.1 Перед archive убедиться, что в tasks.md нет `[ ]`. Проверка: `grep -n "\[ \]" openspec/changes/review-core-close-window-edit-lock/tasks.md`, пусто. Deltas нет (`skip_specs: true`).
