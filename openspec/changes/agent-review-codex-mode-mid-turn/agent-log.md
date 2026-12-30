# Журнал apply: agent-review-codex-mode-mid-turn

## Подготовка (2026-12-29 13:00)

В группу 2 tasks.md добавлена задача 2.4 (порядок замков «очередь ревью, затем задача»).

База кода: ветка `fix/agent-review-codex-mode-mid-turn` от `upstream/main` 2b2847d30 (по поправке основной сессии, не от 3bc219fe7). От 3bc219fe7 отличаются два коммита: версия 0.1.64 в `Cargo.lock` и ссылка в README; `crates/`, `pnpm-lock.yaml`, `src/bindings.ts` не менялись.

### Ответ

1. `/review` сразу после хода в Plan остаётся без ревью. До фикса проверить на живом Codex (задача 1.1), может ли он там писать файлы. Если может: остановиться и спросить, delta самому не дополнять.
2. Ходы, которые Codex начинает сам (`/goal`, завершение фоновой команды), в change не входят. Отдельный proposal не заводить.

### Ответ (2026-12-29 13:02)

1. `/review` после хода с Plan: вариант A. Для `/review`, `/review-branch`, `/review-commit` и `/compact` Plan не учитываем, берём только режим разрешений последнего обычного хода. Прежний ответ «оставить без ревью» отменён: проверка показала, что подагент Plan не наследует и пишет файлы.
2. Отклонённую команду выполнить можно целиком: записи в design.md, tasks.md, agent-log.md, строка на доску, удаление временного git-проекта проверки 1.1, `openspec validate`.

## Группа 1 — промежуточная запись (2026-12-29 13:10)

- 1.1: после хода с Plan и Full access `/review` записал `review-probe.txt` (`touch`) и `review-patch.txt` (apply_patch) без запроса; codex-cli 0.180.0 (app-server демона), подагент шёл с `never`, `danger-full-access`, без Plan. Модель gpt-6-luna, effort low. Логи: `~/.cache/openidea-codex-mode-mid-turn/logs/plan180.{log,out,rollout.txt}`, скрипты `script/plan_review.py`, `script/rollout_summary.py`. Временный git-проект удалён.
- 1.2: ветка от `upstream/main` 2b2847d30, upstream не задан, номера строк сверены выборочно, `crates/ide-agent` с 3bc219fe7 не менялся.
- Вариант A внесён в proposal.md, design.md, delta, tasks.md; `openspec validate agent-review-codex-mode-mid-turn --strict` → valid.

## Группа 1 — group_done (2026-12-29)

status: group_done
change: agent-review-codex-mode-mid-turn progress: 6/17
group: 1. Подготовка и падающие тесты
ветка worktree: `fix/agent-review-codex-mode-mid-turn` (база `upstream/main` 2b2847d30, upstream не задан), код фикса не писал

done:

- 1.1, 1.2 — см. промежуточную запись выше; вариант A внесён в proposal.md, design.md, delta, tasks.md.
- 1.3 — подставной app-server в `native/codex/review_tests.rs`: держит ход открытым, отвечает на `review/start` и `thread/compact/start`, умеет задержать ответ на `turn/start`, запоминает параметры каждого хода; проект — Git-репозиторий. `cargo nextest run -p ide-agent codex --no-fail-fast` → `132 tests run: 125 passed, 7 failed, 1143 skipped`; падают только новые 7, пробный тест `review_fixture_holds_turns_and_queues_full_access_edits` проходит.
- 1.4 — 7 тестов падают без фикса, все на `assert_eq!` очереди ревью (ошибок компиляции и таймаутов нет):
  - `review_stays_on_after_leaving_full_access_mid_turn` — left `[("ask", []), ("read-only", []), ("auto", []), ("auto-review", [])]`, right у всех `["a"]`
  - `review_stays_on_when_plan_is_chosen_mid_turn` — left `[]`, right `["a"]`
  - `review_stays_off_when_plan_is_left_mid_turn` — left `["a"]`, right `[]`
  - `review_setting_turned_on_after_leaving_full_access_follows_the_turn` — left `[]`, right `["b"]`
  - `review_command_follows_the_last_turn_in_full_access` — left `[]`, right `["a"]`
  - `review_command_ignores_the_plan_of_the_last_turn` — left `[]`, right `["a"]`
  - `review_command_as_the_first_message_follows_the_opened_thread` — left `[]`, right `["a"]`
- 1.5 — проходят до фикса: `review_starts_at_once_on_full_access_chosen_mid_turn`, `review_ends_when_full_access_chosen_mid_turn_is_left_again`, `review_follows_the_new_mode_from_the_next_turn`, `review_setting_turned_off_mid_turn_keeps_only_what_waits`, `review_command_after_an_ask_turn_follows_the_selected_mode`.
- 1.6 — из `full.patch` взяты тест `switching_to_bypass_reviews_the_edit_waiting_for_permission` и ветка `write after permission:`; тест проходит. С `approve_pending()` перед первым `sync_review_mode()` падает: `the edit must wait for the mode switch to reconcile disk, left: Some(false), right: Some(true)`. Перестановка возвращена, `lib.rs` без изменений.

Вывод вне репозитория, `~/.cache/openidea-codex-mode-mid-turn/logs/`: `tests-before-fix.log` (14 тестов: 7 прошли, 7 упали), `codex-before-fix.log`, `bypass-approve-first.log`, `bypass-swapped.log`.

diff (worktree):

- `crates/ide-agent/src/native/codex/review_tests.rs` — новый файл: подставной app-server и 13 тестов
- `crates/ide-agent/src/native/codex/mod.rs` — подключён модуль тестов (2 строки)
- `crates/ide-agent/src/tests.rs` — ветка `write after permission:` в `FakeAgent` и тест про Bypass

deviations:

- Проверка в 1.6 переформулирована. Перестановка пары `sync_review_mode()` / `approve_pending()` в конце `set_task_config` тест не роняет (`bypass-swapped.log`): для `mode` раньше, на `lib.rs:4254`, уже отработал первый `sync_review_mode()`. Тест ловит только `approve_pending()` раньше него. В proposal.md («Критерий проверки») сказано про порядок на `lib.rs:4353–4355`; сам текст не менял.
- Тесты на Codex пишут правку через `review_edit` (как существующие тесты ревью), а не событием `fileChange` от подставного сервера.
- Тест на `/compact` в этой группе не писал: он файлов не пишет, его режим проверяется тестами драйвера в 2.1.

questions: нет

не проверено:

- clippy и полный `cargo nextest run -p ide-agent` не запускал (группа 3); `cargo fmt --all --check` проходит.
- Задержка ответа на `turn/start` пока используется только в пробном тесте; тест на смену режима в этот момент — в 2.2.

next: группа 2 (фикс, задачи 2.1–2.4).

### Ответ (группа 1, 2026-12-29)

Группа 1 принята, «го» на группу 2 (задачи 2.1–2.4). Одобрена и правка proposal.md, «Критерий проверки»: тест на висящий запрос защищает порядок первого `sync_review_mode()` (`lib.rs:4254`) относительно `approve_pending()`. Задачу 2.4 сделать до 2.2–2.3. Группу 3 не начинать.

### Ответ (на группу 1, перед группой 2, 2026-12-29)

«Го» на группу 2. Правку proposal.md («Критерий проверки», первый `sync_review_mode()`, `lib.rs:4254`) одобрил. Требования: задача 2.4 до 2.2–2.3 и повторная сверка после фикса; 2.1–2.3 строго по design.md минимальным диффом; тесты группы 1 под фикс не подгонять; показать, что ожидание `_openidea/turn_mode` не зависает; группу 3 не начинать.

## Группа 2 — group_done (2026-12-29)

status: group_done
change: agent-review-codex-mode-mid-turn progress: 10/17
group: 2. Фикс
ветка worktree: `fix/agent-review-codex-mode-mid-turn` (база `upstream/main` 2b2847d30), без коммитов

done:

- proposal.md, «Критерий проверки» — поправлена фраза про порядок `sync_review_mode()` и `approve_pending()`.
- 2.4 (сделана до 2.2–2.3) — обратного порядка «замок задачи, под ним замок очереди» в `crates/ide-agent` нет. Искал grep по всем функциям, которые берут `review.state` (`review_update`, `reconcile`, `review_mode`, `review_join`, `review_turn`, `review_background`, `review_finish`, `review_distrust`, `review_under_way`, `review_rollback`, `save_review`, `load_review`, `review_changed`, `review_commit`), и смотрел вызывающие места: `lib.rs` — `respond`, `set_task_config`, `on_update`, откаты, `shutdown`, фоновые команды, `turn()` и конец хода; в `review.rs` — `sync_review_mode`, `review_setting_changed`, `review_turn`, `review_background`, `review_join`. Везде guard задачи отпущен до вызова. Прямой порядок «очередь, затем задача» есть в `confirm_reported`, `attribute`, `scan`.
  После фикса: новое взятие замка задачи под замком очереди одно — `wanted()` внутри `review_mode` (плюс `providers.read()` в `base_id`; пишущие `providers` замок очереди не берут по тому же grep). Новые взятия замка задачи в `report_turn_mode` и `turn()` — одиночные выражения, guard не переживает их.
- 2.1 — `Thread.runs`: из ответа на открытие до `fit_mode()`, затем из успешного `turn/start`. Тесты в `native/codex/tests.rs`: `commands_before_any_turn_run_with_what_codex_opened_the_thread_with` (новый и возобновлённый разговор, ограничения организации), `a_fork_runs_with_what_codex_opened_it_with`, `commands_run_with_the_permissions_of_the_last_turn_codex_took` (после Plan, отказ на `turn/start`).
- 2.2 — `_openidea/turn_mode` перед каждым ходом, менеджер принимает только от `Driver::Codex`, хранит `TaskState.turn_mode`, сбрасывает перед `review_turn(true)` и перед `review_turn(false)`. Тесты: `review_takes_the_mode_the_turn_was_built_with_while_it_starts`, `review_forgets_the_mode_of_a_turn_that_ended` (completed, interrupted, failed), `a_turn_starts_although_its_mode_is_refused`.
- 2.3 — правило в `config::reviewable_turn`, `review_mode(task, foreseen)` считает ответ при записи. Табличный тест `review::modes::a_running_turn_is_reviewed_by_the_mode_it_runs_with`.

Ожидание `_openidea/turn_mode`:

- ошибка менеджера — тест `a_turn_starts_although_its_mode_is_refused`;
- отмена во время ожидания — тест `a_stop_while_the_mode_is_announced_interrupts_the_turn` (`stopReason: cancelled`, `turn/interrupt` отправлен); `early_cancel` и `PendingPrompt.cancel` не менялись;
- соединение с клиентом закрылось, ответа нет — тест `waiting_for_the_mode_ends_with_the_connection_to_the_client`;
- закрытие задачи и выход Codex — разбором кода: оба сводятся к закрытию соединения, а `ide-jsonrpc::close_transport()` отдаёт всем ждущим запросам `Closed`; отдельных тестов на эти два пути нет;
- взаимного ожидания нет — разбором кода: запрос обрабатывается на blocking-потоке менеджера и берёт только замки `live`, задачи, очереди и `tasks`, ответа драйвера не ждёт; драйвер ждёт внутри своего `block_on`, а ответ доставляет отдельный поток jsonrpc, который занят только неблокирующим `session/cancel`.

проверки:

- 7 тестов, падавших в группе 1, и тесты 1.5, 1.6 проходят; `review_tests.rs` в их утверждениях не менялся (добавлены два теста 2.2, в обвязке — статус окончания хода и ожидание конца хода без требования `Ready`).
- `mode_switch_plan_accept_bypass_default_and_toggle` и `reviewable_modes` проходят без изменений.
- `cargo nextest run -p ide-agent --no-fail-fast` → `1278 tests run: 1278 passed, 6 skipped`.
- `cargo nextest run -p ide-agent --stress-count 20 -E <новые тесты и 1.6>` → `20/20 stress run iterations: 20 passed` (24 теста).
- `cargo fmt --all --check` проходит.
- Вывод в `~/.cache/openidea-codex-mode-mid-turn/logs/`: `tests-after-fix.log`, `ide-agent-after-fix.log`, `stress-after-fix.log`.

diff (worktree, не считая тестов):

- `config.rs` — `TurnMode` и `reviewable_turn`
- `lib.rs` — метод `TURN_MODE_METHOD`, поле `turn_mode` и два сброса, приём запроса, два вызова `review_mode`
- `review.rs` — `review_mode` по задаче, `report_turn_mode`, вызовы из `sync_review_mode` и `review_setting_changed`
- `native/codex/mod.rs` — `Thread.runs`, отправка режима перед ходом
- `native/mod.rs` — описание нового запроса шима
- тесты: `native/codex/tests.rs` (+232), `native/codex/review_tests.rs`, `review.rs` (табличный), `tests.rs` (из группы 1)

deviations:

- `review_mode` принимает задачу и `foreseen: Option<bool>`; значение передаёт только `respond()` (исключение из решения 4).
- Настройку пользователя (`review_option()`) читаю до взятия замков, из `TaskState` при записи берётся всё остальное. Хук автоматизаций читает настройки с диска, под замком очереди этому не место.
- Тест «менеджер принимает режим только от `Driver::Codex`» не писал: проверка — одна строка в `report_turn_mode`, отправляет запрос только `native/codex`.
- Существующему тестовому клиенту драйвера (`native/codex/tests.rs`) добавил ответ на `_openidea/turn_mode`.

questions: нет

не проверено:

- clippy, `cargo nextest run --workspace`, `ide-host agent_review`, `gen:bindings` — группа 3.
- Живой Codex и приложение — задачи 3.3, 3.4.

next: группа 3 (проверки перед PR), по команде.

### Ответ (на группу 2, перед группой 3, 2026-12-29)

Группа 2 принята, оба отклонения тоже. «Го» на группу 3 (задачи 3.1–3.5). Без коммитов, push и записей в GitHub; описание PR — черновиком в `~/.cache/openidea-codex-mode-mid-turn/`. Расхождение живого поведения с design — не чинить, а остановиться и описать. Группу 4 не начинать.
