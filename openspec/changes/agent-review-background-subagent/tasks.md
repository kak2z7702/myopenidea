# Tasks

Код пишем на ветке `fix/agent-review-background-subagent` от `upstream/main` в форке. Папку `openspec` в PR не добавляем. PR открываем только после «да» Alex на готовый текст. Меняются crate `ide-agent`, тесты `ide-host` и документация.

## 1. Воспроизведение

- [ ] 1.1 Подключить `agent_review_background.rs` к `main.rs` (только Unix: агент в тесте на `sh`) и прогнать на `upstream/main` без фикса. Проверка: `cargo test -p ide-host --test integration agent_review_background` → падают `a_background_subagent_edit_after_the_turn_waits_for_review` и `a_background_subagent_edit_of_a_waiting_file_waits_too`.
- [ ] 1.2 Дописать тесты на краевые случаи из proposal. Тест `the_agents_edit_in_a_turn_it_started_itself_waits_for_review` убрать до change `agent-review-self-started-turn`. Проверка: новые тесты про правки субагента без фикса падают, тесты про чужие правки проходят.

## 2. Фикс в `ide-agent`

- [ ] 2.1 Оставлять запись хода с отметкой `over`, пока работает субагент, и удалять её полным пересчётом после последнего (design.md, решения 1 и 2). Проверка: тесты 1.1 проходят.
- [ ] 2.2 Определять автора по карточке субагента и времени правки (решение 3). Проверка: тесты на другую программу, сборку и правку пользователя в том же файле проходят, Undo оставляет строки пользователя.
- [ ] 2.3 Не терять правки субагента на старте следующего хода (решение 4). Проверка: тест, где субагент создаёт 40 файлов, пока уходит сообщение, проходит 20 раз подряд.
- [ ] 2.4 Отметка «идёт ход», коммиты, режим и настройка (решение 5). Проверка: модульный тест в `review.rs`, тесты на смену настройки и на коммит после последнего субагента.

## 3. Документация

- [ ] 3.1 Исправить абзац про процесс, оставшийся после хода, в `docs/en/guide/agents.mdx` и `docs/zh/guide/agents.mdx`. Проверка: `git diff docs` → обе версии говорят про субагента, ограничение с командами и коммит.

## 4. Проверки перед PR

- [ ] 4.1 `cargo fmt --all --check`, `cargo clippy -p ide-agent -p ide-host --all-targets -- -D warnings`, `cargo test -p ide-agent`, `cargo test -p ide-host --test integration agent_review`. Проверка: всё проходит, чужие падения названы в описании PR.
- [ ] 4.2 Повтор в приложении с настоящим Claude Code по шагам из proposal, Islands Light, Islands Dark и узкое окно. В облаке его нет, нужен Mac.
