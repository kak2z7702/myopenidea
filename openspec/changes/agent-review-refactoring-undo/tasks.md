# Tasks

Ветка `fix/agent-review-refactoring-undo` от `upstream/main` 327978ef, коммит 86f591a1. Папку `openspec` в ветку PR не добавляем.

- [x] 1. Тест `agent_review_a_refactoring_undone_or_redone_during_a_turn_is_the_users`. Без фикса падает.
- [x] 2. Тест `agent_review_what_the_agent_writes_during_an_undo_is_its_own`. Без фикса падает.
- [x] 3. Очередь узнаёт о записи до неё и берёт текст из копии отмены.
- [x] 4. То же для отката сорвавшегося рефакторинга, тест `observers_hear_before_and_after_files_are_put_back`.
- [x] 5. Новые тесты и соседний тест отмены переименования 100 раз, по 4 одновременно: 100 из 100.
- [x] 6. `ide-host` agent_review 83, `ide-agent` 1252, `ide-workspace` 399 и 151. fmt и clippy.
- [ ] 7. Весь workspace, macOS и Windows. В облаке не запускали, это покажет CI.
- [ ] 8. Проверка в приложении с настоящим агентом. Не делали.
