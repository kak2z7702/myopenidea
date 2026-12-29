# Tasks

Ветка `feat/agent-review-approve-everything` от `upstream/main` 327978ef, коммит 8a8fbac4. Папку `openspec` в ветку PR не добавляем.

- [x] 1. Тест, которого просил мейнтейнер: правка в режиме, который одобряет всё, отмечена, Keep и Undo работают, ход заканчивается без решения. `agent_review_covers_the_mode_that_approves_everything`.
- [x] 2. Второй тест мейнтейнера: режим, который спрашивает перед каждой записью, остаётся без ревью. `agent_review_leaves_out_a_mode_that_asks_before_each_write`.
- [x] 3. Таблица режимов `review-modes.json` и смена режима посреди хода. Без правки кода оба теста падают.
- [x] 4. `reviewable` в `crates/ide-agent/src/config.rs`.
- [x] 5. Пояснение под настройкой и документация, английские и китайские. Комментарий к настройке в `settings.rs` и `bindings.ts`.
- [x] 6. Снимки до и после в приложении: сборка на Linux, подставной агент в Bypass permissions. До правки меток нет, после видны обе, Undo и Keep сработали.
- [x] 7. clippy и fmt.
- [x] 8. Весь workspace проверил CI на Linux и Windows. Упало по одному тесту, к ревью они не относятся: `ij_auth::unreachable_servers_and_rejected_logins_are_told_apart` (Linux), `library_files::tests::finds_files_of_library_folders` (Windows), в e2e `paneHighlightDrag.spec.ts`. На чистом `main` их не сверяли. На macOS не запускали.
- [x] 10. PR 14571 открыт по слову пользователя.

С настоящим агентом не проверяли, это сказано в PR. Мейнтейнер влил PR 28.12.2026, Auto, Workspace access и Auto review остались без ревью по его решению.
