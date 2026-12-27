# Tasks

Ветка `fix/agent-review-rename-undo` от `upstream/main` 4f90d964 (в нём уже PR 14336 и 14332), последний коммит a35dbc7b. Папку `openspec` в ветку PR не добавляем.

- [x] 1. Тест на отмену и повтор рефакторинга: `agent_review_rename_undone_and_redone_keeps_what_waits`. На `main` падает: «no pending edits».
- [x] 2. Тест на перенос папки из дерева и его отмену: `agent_review_file_move_and_its_undo_keep_what_waits`. На `main` падает так же, причём уже на самом переносе.
- [x] 3. Отмена и повтор сообщают о переносах (`moved`) и о возвращённом тексте (`restored`). Без `restored` тест 1 падает: очередь держит старый текст.
- [x] 4. `FileMoves::perform` и `undo` сообщают о переносах.
- [x] 5. Проверка диска посреди переноса ничего не забывает: `agent_review_a_scan_during_a_file_move_forgets_nothing`.
- [x] 6. Три новых теста 100 раз подряд, по 5 одновременно: 100 из 100. До пункта 5 падал 1 прогон из 30.
- [x] 7. `ide-agent`: 1221 прошли. `ide-workspace`: 397 из 398. `ide-host`, тесты `agent_review`: 78 из 79. Два непрошедших теста падают в облаке и на `main`, причины в черновике PR.
- [x] 8. `cargo fmt --all --check`, clippy трёх модулей.
- [ ] 9. Весь workspace, macOS и Windows. В облаке не запускали, это покажет CI.
- [ ] 10. Проверка в приложении с настоящим агентом. Не делали.
