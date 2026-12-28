# Tasks

Ветка `fix/agent-edit-queue-scan` от `upstream/main` 13d99365b, коммит 5ecd3cb68. Папку `openspec` в ветку PR не добавляем.

- [x] 1. Тест, который падает до фикса: `a_save_does_not_wait_for_the_repository_to_be_read`. Держит `git status` и в это время сохраняет файл. На `main`: «a save waits for the repository to be read: Timeout».
- [x] 2. Тест на начало хода: `what_is_saved_while_a_turn_starts_is_the_users`. На `main` падает: ход не начинается, пока очередь заперта.
- [x] 3. `review_prefetch` отдаёт список изменённых файлов, `scan` берёт готовый.
- [x] 4. Пометка `starting` и `review_before_prompt`. Тест `a_change_on_disk_before_the_prompt_is_not_the_agents`.
- [x] 5. `cargo test -p ide-agent --lib`: 1214 прошли, 0 упали, 6 пропущены. Из семи полных прогонов на ветке в одном завис `turn_checkpoint_runs_concurrently_with_session_startup_but_completes_before_prompt`, в другом упал `cancellation_stops_the_running_process_tree`. Оба очередь ревью не используют, повторить зависание не удалось, причину не нашёл.
- [x] 6. `cargo test -p ide-host --test integration agent_review`: 75 из 76. Не прошёл `agent_review_commit_of_a_filtered_file_accepts_the_users_only`: проходит через раз, потому что облачная среда не даёт Git запускать фильтры при сравнении. В своём CI или на Mac его надо увидеть зелёным.
- [x] 7. `cargo fmt --all --check`, `cargo clippy --locked -p ide-agent --all-targets -- -D warnings`.
- [x] 8. Замер на 20 000 файлов, до и после.
- [ ] 9. `cargo nextest run --workspace`, clippy всего workspace, macOS и Windows. В облаке не запускали, это покажет CI.
- [ ] 10. Проверка в приложении с настоящим агентом. Не делали.
