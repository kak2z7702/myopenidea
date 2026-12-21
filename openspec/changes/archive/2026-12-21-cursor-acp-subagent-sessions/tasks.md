# Tasks

Код этого change — crate `ide-agent`. Фронтенд не менять, пока живая проверка не покажет обратное.

## 1. Договорённость о субагентах

- [x] 1.1 В `client_capabilities()` (`crates/ide-agent/src/acp/mod.rs`) добавить `_meta.subagents: {}`, сохранив верхний `subagents: {}` и `_meta.parameterizedModelPicker: true`; тест `the_negotiating_request_carries_both_versions` в `crates/ide-agent/src/acp/tests.rs` обновить под новый `_meta`. Проверка: `cargo nextest run -p ide-agent the_negotiating_request_carries_both_versions` → тест проходит, ожидаемый `_meta` совпадает с `initialize_params`, оба `subagents` — пустые объекты.

## 2. Перевод AIR-событий Cursor

- [x] 2.1 В слое `Dialect` (`crates/ide-agent`) переводить `subagent_spawned` и `subagent_state_update` в `subagent_update` по таблице `design.md`, для поколения 1 и 2, до передачи во внутренний обработчик. Перевод не зависит от провайдера. Spawn помечать `_meta.openidea.announce: true`, финал переводить без `title` и `description`. Стандартный `subagent_update` не менять. Проверка: `cargo nextest run -p ide-agent` с новым тестом диалекта v1 и v2 → spawn даёт `sessionId` = `subagentSessionId`, `title`/`description` из `name`/`task`, `state.running` и `_meta.openidea.announce: true`; состояния `completed|failed|cancelled|disconnected` дают `idle` с нужным `stopReason`, без `title`, `description` и пометки.
- [x] 2.2 Сохранить `_meta.cursor.toolCallId` на переведённом `subagent_update`. Проверка: `cargo nextest run -p ide-agent` → тест диалекта видит тот же `toolCallId` на выходе.

## 3. Маршрутизация дочерней сессии и строка Task

- [x] 3.1 В `ide-agent` маршрутизировать уведомления Cursor до обработки состояния родителя в `on_update_for_epoch`; задачу Cursor определять по `self.shared.base_id(&provider) == "cursor"`, у остальных провайдеров путь не менять. Основную сессию определять по `Live::session` с открытым `peer`, во время `session/load` — по id из запроса (новое поле задачи, `design.md` §3). Проверка: `cargo nextest run -p ide-agent` → вывод ребёнка после spawn виден только у него в исходном порядке, его настройки и usage не меняют родителя; во время `session/load` кадр с id из запроса идёт в родителя; до ответа `session/new` кадр с любым id идёт в родителя без задержки.
- [x] 3.2 В `Timeline` заменить связанный Task карточкой на месте. Проверка: `cargo nextest run -p ide-agent` → тест с `flush` до и после spawn получает полный `Entry` по исходному индексу, следующая запись обновляется по собственному индексу. При обоих порядках событий поздние `tool_call` и `tool_call_update` не возвращают Task. Без связи и в другой ленте инструменты сохраняются.
- [x] 3.3 Прогнать существующие тесты карточек: `a_subagent_gets_a_card_in_its_parent_and_its_own_timeline`, `a_captured_subagent_gets_its_card_and_timeline`, `subagents_get_their_own_conversation`. Проверка: `cargo nextest run -p ide-agent a_subagent_gets_a_card_in_its_parent_and_its_own_timeline a_captured_subagent_gets_its_card_and_timeline subagents_get_their_own_conversation` → все три проходят.
- [x] 3.4 В `on_update_for_epoch` (`ide-agent`) в задаче Cursor отбрасывать кадр, у которого внешний `sessionId` не основная сессия и не известный ребёнок. Проверка: `cargo nextest run -p ide-agent` → в задаче Cursor кадр с неизвестным id не появляется в ленте родителя и не создаёт записей; в задаче другого провайдера тот же кадр попадает в ленту родителя, а его настройки и usage применяются к задаче.
- [x] 3.5 В `Conversation::apply` / `Timeline::subagent` (`ide-agent`) для существующей карточки на кадре с `_meta.openidea.announce: true` не менять `status`, `error` и `ended_ms`, заполнять только пустые `title`/`description`; затем проверить повторные и некорректные AIR-события. Проверка: `cargo nextest run -p ide-agent` → финал до spawn карточку не создаёт и в родителя не пишется; повтор spawn после финала оставляет одну завершённую карточку с именем и описанием, `ended_ms` не сбрасывается; нативный `subagent_update` с `state.running` без пометки переводит карточку в работу; новый id даёт отдельную карточку. Пустой id, ссылка на себя и неизвестное состояние не создают карточек.

## 4. Сохранение и повторное открытие

- [x] 4.1 Убедиться, что карточка Cursor сохраняется в `entries`, переписка в `subagents` и обе восстанавливаются новым `AgentManager` из того же каталога. Проверка: `cargo nextest run -p ide-agent` → тест сохранения/восстановления проверяет итог и содержимое переписки через новый менеджер, прерванный запуск получает `Cancelled`.
- [x] 4.2 На пути `adopts_replay` перевод spawn и сокрытие Task тоже работают. Проверка: `cargo nextest run -p ide-agent` → при пустой истории с id сессии replay даёт одну карточку без связанной строки Task. При непустой истории replay не дублирует вывод и не пересобирает старую задачу с единственной строкой Task.

## 5. Живая проверка и проверки crate

- [x] 5.1 В приложении открыть задачу Cursor и попросить дочернего агента закрыть сессию через две минуты. Проверка: `pnpm dev:app` → пока агент работает, в ленте карточка и над полем ввода фишка, как у Claude/Codex; строки `Task: …` этого запуска нет. Открыть фишку и карточку, сверить переписку и отсутствие дочернего вывода у родителя. Зафиксировать результат в Islands Light, Islands Dark и на узком окне.
- [x] 5.2 Дождаться завершения дочернего агента, перезапустить IDE и снова открыть задачу. Проверка: повторный запуск `pnpm dev:app` → карточка и переписка на месте, фишки нет, итог успешный. Повторить с перезапуском во время работы → остановка без фишки.
- [x] 5.3 Тем же сценарием проверить Claude Code и Codex. Проверка: `pnpm dev:app` → карточка и фишка открывают переписку, после завершения остаётся карточка.
- [x] 5.4 Прогнать проверки crate. Проверка: `cargo fmt --all --check` → без замечаний; `cargo clippy -p ide-agent --all-targets -- -D warnings` → без замечаний; `cargo nextest run -p ide-agent` → все тесты проходят.

## 6. Сверка перед archive

- [x] 6.1 Сверить delta `specs/agent-subagent-sessions/spec.md` с итогом apply; в ADDED нет формулировок «как раньше». Проверка: `openspec validate cursor-acp-subagent-sessions --strict` → проходит; текст delta совпадает с наблюдаемым поведением окна Agents.
