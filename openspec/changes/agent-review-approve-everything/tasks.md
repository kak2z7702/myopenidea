# Tasks

Ветка `feat/agent-review-approve-everything` от `upstream/main` 327978ef, коммит 8a8fbac4. Папку `openspec` в ветку PR не добавляем.

- [x] 1. Тест, которого просил мейнтейнер: правка в режиме, который одобряет всё, отмечена, Keep и Undo работают, ход заканчивается без решения. `agent_review_covers_the_mode_that_approves_everything`.
- [x] 2. Второй тест мейнтейнера: режим, который спрашивает перед каждой записью, остаётся без ревью. `agent_review_leaves_out_a_mode_that_asks_before_each_write`.
- [x] 3. Таблица режимов `review-modes.json` и смена режима посреди хода. Без правки кода оба теста падают.
- [x] 4. `reviewable` в `crates/ide-agent/src/config.rs`.
- [x] 5. Пояснение под настройкой и документация, английские и китайские. Комментарий к настройке в `settings.rs` и `bindings.ts`.
- [x] 6. Снимки до и после в приложении: сборка на Linux, подставной агент в Bypass permissions. До правки меток нет, после видны обе, Undo и Keep сработали.
- [x] 7. clippy и fmt.
- [ ] 8. Весь workspace, macOS и Windows. В облаке не запускали, это покажет CI.
- [ ] 9. Проверка с настоящим агентом. Не делали.
- [ ] 10. PR открывает только слово Алекса.
