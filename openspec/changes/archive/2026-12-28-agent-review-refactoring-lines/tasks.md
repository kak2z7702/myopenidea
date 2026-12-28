# Tasks

Ветка `fix/agent-review-refactoring-lines` от `upstream/main` 7f18ecc4b, коммит f8709490. Папку `openspec` в ветку PR не добавляем.

- [x] 1. Тест `agent_review_a_refactoring_during_a_turn_is_the_users`. На `main` падает 25 раз из 25.
- [x] 2. Прочитав файл, очередь учитывает сообщения о правках, которых ещё не разобрала.
- [x] 3. Файл с правкой IDE, которую документ ещё не сохранил, с диска не сверяется. Без этого тест изредка падал.
- [x] 4. Новый тест 60 раз подряд, по 3 одновременно: 60 из 60.
- [x] 5. `ide-host`, тесты `agent_review`: 78 из 78. `ide-agent`: 1245 прошли. fmt и clippy.
