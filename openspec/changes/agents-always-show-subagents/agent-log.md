# Журнал apply: agents-always-show-subagents

Старт PR 1 (2026-12-22 09:41). Worktree `.worktrees/claude-resumed-subagents`, ветка `fix/claude-resumed-subagents` без upstream, база bcf69052b. `pnpm install` прошёл (задача 1.1).
Codex: сессия 01a29cb4-10dd-7f11-9f92-300d93fc8783 (первый вызов — задача 1.2).

Смена модели (2026-12-22 09:50): по решению пользователя, переданному основной сессией, код с задач 3.x пишет gpt-6.2-astra, effort medium, в новой сессии Codex. Задачи 1.2 и 2.1-2.8 написаны gpt-6.3-astra (сессия выше).

## Группа 1 — group_done (2026-12-22 10:16)

status: group_done
change: agents-always-show-subagents progress: 3/39
group: 1. PR 1: worktree, фикстуры, состояние до фикса

done:

- 1.1 worktree и ветка без upstream; git branch --show-current -> fix/claude-resumed-subagents
- 1.2 четыре фикстуры; rg по запрещённым словам -> пусто; task_started: itself 3, permission 2, parallel 7, twice 5; все четыре прочитаны целиком, русского текста, путей и id сессий нет
- 1.3 шесть кадров before-*.png в /tmp/subagents-pr1/ (dev-приложение этого worktree, тестовый проект /tmp/subagents-demo); на г1 карточка «готово», фишки нет

diff:

- crates/ide-agent/tests/fixtures/claude/resumed_{twice,parallel,itself,permission}.jsonl — обезличенные потоки

deviations:

- after-restart кадры снимал на копии того же бинарника (cargo run пересобрал бы уже изменённые тесты), vite поднят на том же порту
- запрос разрешения на команду не называет субагента в карточке ни до, ни после: фронтенд для команд всегда пишет «<provider> wants to run a command» (src/features/agents/permission.ts); имя есть только в title записи и у запросов без command
  questions: нет
  next: группа 2

## Группа 2 — group_done (2026-12-22 10:16)

status: group_done
change: agents-always-show-subagents progress: 11/39
group: 2. PR 1: тесты, которые падают до фикса

done:

- 2.1-2.8 семь регрессионных и три охранных теста; cargo nextest run -p ide-agent --no-fail-fast на коде upstream/main -> 993 tests run: 986 passed, 7 failed, 6 skipped; упали только тесты 2.1-2.7, все на assert

Вывод прогона до фикса (для описания PR):

```
FAIL [   0.012s] (112/993) ide-agent conversation::tests::a_resumed_subagent_starts_a_new_message
FAIL [   0.016s] (196/993) ide-agent native::claude::tests::a_report_of_another_run_leaves_the_current_one
FAIL [   0.014s] (197/993) ide-agent native::claude::tests::a_resumed_subagent_waits_for_permission
FAIL [   0.013s] (198/993) ide-agent native::claude::tests::a_resumed_subagent_works_again_and_shows_its_new_answer
FAIL [   0.045s] (199/993) ide-agent native::claude::tests::a_reloaded_session_knows_its_subagents
FAIL [   0.013s] (200/993) ide-agent native::claude::tests::a_subagent_that_resumes_itself_works_again
FAIL [   0.015s] (246/993) ide-agent native::claude::tests::subagents_resumed_together_finish_on_their_own
Summary [  39.799s] 993 tests run: 986 passed, 7 failed, 6 skipped
thread 'conversation::tests::a_resumed_subagent_starts_a_new_message' panicked at crates/ide-agent/src/conversation.rs:442:9:
left: [Agent { text: "onetwo" }]
right: [Agent { text: "one" }, Agent { text: "two" }]
thread 'native::claude::tests::a_report_of_another_run_leaves_the_current_one' panicked at crates/ide-agent/src/native/claude/tests.rs:2082:13:
left: Done
right: Running
thread 'native::claude::tests::a_resumed_subagent_waits_for_permission' panicked at crates/ide-agent/src/native/claude/tests.rs:2115:9:
left: Done
right: NeedsInput
thread 'native::claude::tests::a_resumed_subagent_works_again_and_shows_its_new_answer' panicked at crates/ide-agent/src/native/claude/tests.rs:2015:13:
left: Done
right: Running
thread 'native::claude::tests::a_reloaded_session_knows_its_subagents' panicked at crates/ide-agent/src/native/claude/tests.rs:1008:9:
left: String("root")
right: "child"
thread 'native::claude::tests::a_subagent_that_resumes_itself_works_again' panicked at crates/ide-agent/src/native/claude/tests.rs:2051:5:
left: [Running, Done, Done]
right: [Running, Done, Running]
thread 'native::claude::tests::subagents_resumed_together_finish_on_their_own' panicked at crates/ide-agent/src/native/claude/tests.rs:2029:13:
left: [(Done, Some("alpha1")), (Done, Some("beta1"))]
right: [(Running, Some("alpha1")), (Done, Some("beta2"))]
```

diff:

- crates/ide-agent/src/conversation.rs — три теста (cfg(test))
- crates/ide-agent/src/native/claude/tests.rs — помощники фикстур и семь тестов

deviations: нет
questions: нет
next: группа 3
Codex gpt-6.2-astra: сессия 01a29cd2-c0ab-7be2-891b-afb692eb3a87 (с группы 3).

## Группа 3 — group_done (2026-12-22 10:26)

status: group_done
change: agents-always-show-subagents progress: 16/39
group: 3. PR 1: фикс

done:

- 3.1-3.4 фикс по решениям 1-8 (gpt-6.2-astra), diff прочитан и сверен с design.md
- 3.5 cargo nextest run -p ide-agent -> 993 tests run: 993 passed, 6 skipped (в песочнице Codex падали 14 swarm-тестов, вне её зелёные); тесты replay_subagent и tool_calls_plans_and_subagents не менялись

Вывод прогона после фикса (для описания PR):

```
Summary [  37.671s] 993 tests run: 993 passed, 6 skipped
PASS [   0.013s] (110/993) ide-agent conversation::tests::a_resumed_subagent_keeps_its_start_time_and_settles_on_restart
PASS [   0.012s] (111/993) ide-agent conversation::tests::a_resumed_subagent_starts_a_new_message
PASS [   0.014s] (197/993) ide-agent native::claude::tests::a_report_of_another_run_leaves_the_current_one
PASS [   0.015s] (198/993) ide-agent native::claude::tests::a_resumed_subagent_waits_for_permission
PASS [   0.015s] (199/993) ide-agent native::claude::tests::a_resumed_subagent_works_again_and_shows_its_new_answer
PASS [   0.014s] (200/993) ide-agent native::claude::tests::a_subagent_that_resumes_itself_works_again
PASS [   0.073s] (205/993) ide-agent native::claude::tests::a_reloaded_session_knows_its_subagents
PASS [   0.013s] (246/993) ide-agent native::claude::tests::subagents_resumed_together_finish_on_their_own
```

diff:

- crates/ide-agent/src/native/claude/translate.rs — поиск по tool_use_id/task_id, заход по run_id, счётчик запросов, agentId из результата Agent
- crates/ide-agent/src/timeline.rs, conversation.rs — новый заход запечатывает сообщение в ленте субагента

deviations: нет
questions: нет
next: группа 4

## Группа 4 — group_done (2026-12-22 11:48)

status: group_done
change: agents-always-show-subagents progress: 22/39
group: 4. PR 1: проверка и коммит

done:

- 4.1 в приложении с фиксом: г1 — фишка есть, карточка «работает», потом ответ «two»; г2 — то же; запрос разбуженного субагента — фишка «ждёт ответа», title записи «general-purpose: ...»; после перезапуска и после выгрузки по простою (процесса claude через 5 минут не было) запрос ждёт ответа; перезапуск посреди захода — «остановлен»
- 4.2 «Стоп» у разбуженного — «остановлен», фишка ушла; самостоятельное продолжение вернуло фишку, ответ «finished»; а, б (три фишки), в — как в research.md; приложение и vite остановлены
- 4.3 cargo fmt --all --check -> без замечаний; cargo clippy --workspace --all-targets -- -D warnings -> exit 0 (только старые предупреждения манифестов)
- 4.4 cargo nextest run --workspace --no-fail-fast -> 11202 run: 11199 passed, 3 failed, 314 skipped. ide-run pathing_jar_runs_with_a_local_jdk и ide-profiler jfr_dump падают и на bcf69052b (файлы ide-agent временно вернули к базе); ide-host light_edit_trust в одиночку проходит и с фиксом, и на базе
- 4.5 pnpm gen:bindings -> src/bindings.ts без изменений
- 4.6 коммит ded55a8c3 в fix/claude-resumed-subagents, git status пустой, 8 файлов, только crates/ide-agent

diff (8 files changed, 479 insertions(+), 25 deletions(-)):

- translate.rs 105, timeline.rs 12, conversation.rs 62 (в основном тесты), native/claude/tests.rs 207, четыре фикстуры 118 строк

Скриншоты, /tmp/subagents-pr1/ (все просмотрены; в кадре только тестовый проект /private/tmp/subagents-demo, имён, почты и других проектов нет):

- before-g1-light / -dark / -narrow — идёт второй заход: карточка «готово», фишки нет
- after-g1-light / -dark / -narrow — то же состояние: карточка «работает», фишка есть
- after-g1-finished — карточка «готово», Result «two»
- before-permission — запрос есть, карточка «готово», фишки нет (сообщение дошло, пока шёл разбуженный заход)
- after-permission — запрос, карточка и фишка ждут ответа (новая задача, заход после SendMessage)
- before-restart-midrun — после перезапуска карточка «готово»; after-restart-midrun — «остановлен»
- before-permission-restart — запрос сразу «Cancelled»; в тексте ответа агента есть фраза «It wrote its report in Russian»
- after-permission-restart — запрос ждёт ответа, фишка ждёт ответа

deviations:

- карточка запроса на команду не называет субагента ни до, ни после: фронтенд пишет «Claude Code wants to run a command» (src/features/agents/permission.ts). Имя есть в title записи и видно у запросов без command («Allow tool call? general-purpose: Write probe-three.txt», проверено после выгрузки по простою, без кадра). Формулировка delta «запрос назван его именем» для команд на экране не выполняется
- решение 7 design: если разбуженный заход остановить до первого текста, прошлый ответ не остаётся, карточка получает summary из уведомления (описание задачи, «Timer check»). Так же ведёт себя остановка первого захода; код не меняли
- кадры после перезапуска снимали на копии собранного бинарника с vite на том же порту; процесс claude после SIGTERM приложения остаётся сиротой, его завершали по PID
- пока экран был заблокирован, кадры не снимались (WebView не перерисовывался); проверки 4.1/4.2 сделаны по DOM и файлу задачи, кадры «после» сняты позже отдельными прогонами
- в 11:01:51 кто-то за компьютером нажал «Allow for This Session» в тестовом приложении (настоящее событие ввода), сценарий повторили
- upstream/main за время работы ушёл на 19 коммитов; есть конфликт в native/claude/tests.rs (translate.rs и timeline.rs сливаются сами). Ветку не ребейзили: вся проверка сделана на bcf69052b
  questions: нет
  next: группа 5 по отдельному сообщению; перед пушем PR 1 — ребейз на свежий upstream/main и повтор проверок

### Описание PR 1

Title: fix(agents): keep resumed Claude subagents visible and answerable

```markdown
## What and why

A finished Claude subagent that started working again (through `SendMessage`, or on its own when its background command ended) still looked done: no chip above the composer, and its new answer never reached the card. A permission request from it didn't mark it as waiting, and after an IDE restart or idle release it went to the main session, where the end of the turn could cancel it before the user saw it. The cause was that task events were matched only by the launching call's `tool_use_id`; they are now matched by `task_id` too, runs are told apart by `run_id`, and `agentId` from the `Agent` result restores the link on replay.

## How it was verified

- [x] Bug fix: seven new tests on sanitised Claude Code 2.1.353 streams. `cargo nextest run -p ide-agent --no-fail-fast`
  - before the fix (bcf69052b plus the tests): `993 tests run: 986 passed, 7 failed, 6 skipped`
  - after: `993 tests run: 993 passed, 6 skipped`
  - `a_resumed_subagent_works_again_and_shows_its_new_answer`, `subagents_resumed_together_finish_on_their_own`, `a_subagent_that_resumes_itself_works_again`, `a_report_of_another_run_leaves_the_current_one`, `a_resumed_subagent_waits_for_permission`, `a_reloaded_session_knows_its_subagents`, `a_resumed_subagent_starts_a_new_message`
- `cargo fmt --all --check`, `cargo clippy --workspace --all-targets -- -D warnings`: clean
- `cargo nextest run --workspace`: `11202 tests run: 11199 passed, 3 failed, 314 skipped`. `pathing_jar_runs_with_a_local_jdk` and `jfr_dump` also fail without this change; `light_edit_trust` passes when run alone.
- `pnpm gen:bindings`: no change to `src/bindings.ts`
- In the app (macOS, Claude Code 2.1.353): resumed subagent has a running chip and then shows the new answer; permission requests wait for an answer in the same process, after a restart and after the 5 minute idle release; a restart during a resumed run shows the card as stopped; Stop Subagent works on a resumed run; self-resume, single, parallel and background subagents behave as expected.
- Before/after, same scenario (no UI code changed):
  <before-g1-light> <after-g1-light> <after-g1-finished>
  <before-g1-dark> <after-g1-dark>
  820×700: <before-g1-narrow> <after-g1-narrow>
  Permission: <before-permission> <after-permission>
  After restart: <before-permission-restart> <after-permission-restart> <before-restart-midrun> <after-restart-midrun>
- Also affected: `timeline.rs` / `conversation.rs` are shared, so a resumed subagent of any provider now starts a new message in its conversation. Covered by the `ide-agent` tests; other providers weren't run in the app.

## Review focus

- A `stopped` report with neither `run_id` nor `tool_use_id` is ignored, so a late report about the previous process can't close a new run.
- The command approval card still says "Claude Code wants to run a command" without the subagent's name; that is unchanged frontend behaviour.
- If a resumed run is stopped before it says anything, the card's result becomes the task description, as for a stopped first run.
```

## Группа 4, ребейз и подготовка к отправке — group_done (2026-12-22 13:10)

status: group_done
change: agents-always-show-subagents progress: 22/39
group: 4. PR 1: ребейз после ревью

done:

- ветка ребейзнута на upstream/main 025b5eadf, коммит dca0b59f8; конфликт в native/claude/tests.rs решён (gpt-6.2-astra): оставлены тесты обеих сторон, наши строки совпадают с прежними, кроме импорта AgentEntry, который уже есть в upstream
- b8eae4975 и 04ca1ff25 смысл фикса не меняют: первый правит только history::is_turn_start; второй добавляет строки про сжатие в translate.rs, mod.rs, timeline.rs (replay теперь отдаёт транслятору compact_boundary, выход процесса зовёт ещё stop_compaction), ветки task_started/task_notification, дети и subagent() не затронуты, conversation.rs не менялся. history::chain по-прежнему идёт по parentUuid, риск из design про сжатие контекста остаётся
- до фикса на новой базе (translate.rs, timeline.rs и боевой код conversation.rs из 025b5eadf, наши тесты): 1004 tests run: 997 passed, 7 failed, 6 skipped; упали те же семь тестов
- после: fmt чисто; clippy exit 0; ide-agent 1004 passed, 6 skipped; workspace 11231 run: 11228 passed, 3 failed, 315 skipped; pnpm gen:bindings без изменений
- pathing_jar_runs_with_a_local_jdk и jfr_dump падают и с файлами ide-agent из upstream/main; light_edit_trust проходит и с ними, и в одиночку с фиксом
- кадры: before-permission переснят на коде базы тем же сценарием, что after-permission; after-permission заменён кадром с итогового коммита (та же команда, что в before); г1 и перезапуск посреди захода на итоговом коммите выглядят как прежние after-*, их не меняли
- delta и решение 7 design.md приведены к факту (gpt-6.2-astra); openspec validate --strict проходит
- приложение и vite остановлены

deviations:

- upstream/main за время проверки снова ушёл вперёд (конфликтов нет, crates/ide-agent не менялся); повторно не ребейзили
- в proposal.md критерий «запрос подписан субагентом» не менял: поправить просили delta и design
- на новой базе в приложении заново проверены г1, запрос разрешения и перезапуск посреди захода; перезапуск с запросом, выгрузка по простою, «Стоп», самостоятельное продолжение, параллельные и фоновый проверялись на bcf69052b

questions: нет
next: пуш и PR делает основная сессия; группы 5-8 по отдельному сообщению

### Описание PR 1 (актуальное, заменяет предыдущее)

Title: fix(agents): keep resumed Claude subagents visible and answerable

```markdown
## What and why

A finished Claude subagent that started working again (through `SendMessage`, or on its own when its background command ended) still looked done: no chip above the composer, and its new answer never reached the card. A permission request from it didn't mark it as waiting, and after an IDE restart or idle release it went to the main session, where the end of the turn could cancel it before the user saw it. The cause was that task events were matched only by the launching call's `tool_use_id`; they are now matched by `task_id` too, runs are told apart by `run_id`, and `agentId` from the `Agent` result restores the link on replay.

## How it was verified

- [x] Bug fix: seven new tests on sanitised Claude Code 2.1.353 streams. `cargo nextest run -p ide-agent --no-fail-fast`
  - before the fix (025b5eadf plus the tests): `1004 tests run: 997 passed, 7 failed, 6 skipped`
  - after: `1004 tests run: 1004 passed, 6 skipped`
  - `a_resumed_subagent_works_again_and_shows_its_new_answer`, `subagents_resumed_together_finish_on_their_own`, `a_subagent_that_resumes_itself_works_again`, `a_report_of_another_run_leaves_the_current_one`, `a_resumed_subagent_waits_for_permission`, `a_reloaded_session_knows_its_subagents`, `a_resumed_subagent_starts_a_new_message`
- `cargo fmt --all --check`, `cargo clippy --workspace --all-targets -- -D warnings`: clean
- `cargo nextest run --workspace`: `11231 tests run: 11228 passed, 3 failed, 315 skipped`. `pathing_jar_runs_with_a_local_jdk` and `jfr_dump` also fail without this change; `light_edit_trust` passes when run alone.
- `pnpm gen:bindings`: no change to `src/bindings.ts`
- In the app (macOS, Claude Code 2.1.353), on this commit: a resumed subagent has a running chip and then shows the new answer; its permission request marks the card and chip as waiting; a restart during a resumed run shows the card as stopped.
- Also in the app, on the same change before rebasing (bcf69052b): permission requests wait for an answer after a restart and after the 5 minute idle release; Stop Subagent works on a resumed run; self-resume, single, parallel and background subagents behave as expected.
- Before/after, same scenario (no UI code changed):
  <before-g1-light> <after-g1-light> <after-g1-finished>
  <before-g1-dark> <after-g1-dark>
  820×700: <before-g1-narrow> <after-g1-narrow>
  Permission: <before-permission> <after-permission>
  After restart: <before-permission-restart> <after-permission-restart> <before-restart-midrun> <after-restart-midrun>
- Also affected: `timeline.rs` / `conversation.rs` are shared, so a resumed subagent of any provider now starts a new message in its conversation. Covered by the `ide-agent` tests; other providers weren't run in the app.

## Review focus

- A `stopped` report with neither `run_id` nor `tool_use_id` is ignored, so a late report about the previous process can't close a new run.
- The command approval card still says "Claude Code wants to run a command" without the subagent's name; that is unchanged frontend behaviour.
- If a resumed run is stopped before it says anything, the card's result becomes the task description, as for a stopped first run.
```

Старт PR 2 (2026-12-22 13:29). PR 1 (#12230) влит. Worktree .worktrees/finished-subagents-list, ветка feat/finished-subagents-list без upstream, база 566e454b4; pnpm install прошёл (задача 5.1). Код пишет gpt-6.2-astra, новая сессия.

Codex gpt-6.2-astra для PR 2: сессия 01a29d83-d2c0-7aa3-b784-72eef0e721b4.

## Группы 5-6 PR 2 — group_done (2026-12-22 13:37)

status: group_done
change: agents-always-show-subagents progress: 28/39

done:

- 5.1, 5.2 worktree; e2e/agentFinishedSubagents.spec.ts; кадры before-* в /tmp/subagents-pr2/ (скрипт съёмки вне репо)
- 6.1-6.4 выборка, FinishedSubagentList/FinishedSubagents, тексты en/zh, подключение в ActivityBar; model.test.ts: до функции 1 failed (finishedSubagents is not a function), после 1 passed; vitest 4 файла 85 passed, 9 skipped; typecheck чисто; playwright --workers=1 9 passed

deviations:

- съёмка и e2e идут с --workers=1 и OPENIDEA_E2E_PORT=1467: с параллельными воркерами на холодном vite пять тестов не дождались загрузки workbench
  questions: нет
  next: группа 7

## Группа 7 PR 2 — group_done (2026-12-22 13:43)

status: group_done
change: agents-always-show-subagents progress: 32/39

done:

- 7.1-7.4 раскрытость и последняя строка в SessionEditor, фокус, действие agents.showFinishedSubagents, абзацы в docs en/zh
- по кадрам группы 6: значок у чипа (тот же, что на карточке субагента), тип ограничен 35% ширины строки
- playwright --workers=1: 13 passed (5 сценариев спеки и 8 вариантов съёмки)

deviations:

- чип получил значок toolwindow-agents (в design значка нет)
  questions: нет
  next: группа 8

## Группа 8 PR 2 — group_done (2026-12-22 15:03)

status: group_done
change: agents-always-show-subagents progress: 37/39
group: 8. PR 2: проверка и коммит

done:

- 8.1 на 43cb65265: typecheck, lint, format:check, knip чисто; pnpm build (до правки двух комментариев) ok; pnpm test 28388 passed, 1 failed, 48 skipped — падает rc.test ":action ids" и без наших файлов на 566e454b4, на main починен в #12238
- 8.2 пять спек на 43cb65265: 33 passed; все e2e/agent*.spec.ts (до правки комментариев): 269 passed
- 8.3 кадры before-_/after-_ в /tmp/subagents-pr2/
- 8.4 в приложении, живая задача Claude, настоящие нажатия клавиш (System Events, только пока окно приложения активно): Find Action, Enter, Back, возврат на строку, Tab, вторая переписка, Shift+Tab на чип, Space; кадры after-app-1..11; приложение остановлено
- 8.5 коммит 43cb65265, база 566e454b4; git status пустой; конфликтов с upstream/main нет, src/features/agents там не менялся, поэтому без ребейза

deviations:

- у чипа есть значок toolwindow-agents
- тип в строке ограничен 35% ширины
- раскрытость и последняя строка в SessionEditor, компонент передаётся в ActivityBar готовым элементом (finishedList): для переноса в заголовок достаточно отдать его туда
- на телефоне не запускали, только по коду
  questions: нет
  next: пуш и PR делает основная сессия; группа 9 после слияния

### Описание PR 2

Title: feat(agents): list a task's finished subagents above the composer

```markdown
Refs #9874

## What and why

Once a subagent finishes, stops or fails, its chip above the composer goes away, and the only way back to it is its card somewhere in the transcript. A "Subagents · N finished" chip now sits in the activity bar. It expands into a list with each subagent's outcome, description, type and finish time, latest first, and a row opens its conversation. Subagents at work keep their own chips.

The list only gives access to existing conversations. It adds no metrics or parallel views, so it doesn't resolve #9874.

## How it was verified

**Tests:** `model.test.ts`, `FinishedSubagents.test.tsx`, a focus case in `sessionFocus.test.tsx`, and `e2e/agentFinishedSubagents.spec.ts` (count, order, opening a conversation, focus on return and when a row disappears, the action from Find Action).

**Other checks:**

- `pnpm typecheck`, `pnpm lint`, `pnpm format:check`, `pnpm knip`, `pnpm build`: clean
- `pnpm test`: `28388 passed, 1 failed, 48 skipped`. The failure (`vim/rc.test.ts > :action ids`) happens without this change on 566e454b4 and is fixed on main by #12238.
- `pnpm e2e e2e/agent*.spec.ts`: `269 passed`

**In the app** (macOS, Claude Code 2.1.353), keyboard only, on a task with two finished subagents: Show Finished Subagents from Find Action, open a row, Back returns to the same row, Tab to the next one, Shift+Tab to the chip, Space collapses the list.

**Also affected:** the activity bar is now shown whenever a task has a finished subagent. No backend or IPC change. Not run on a phone; the chip is hidden there.

### Screenshots

| | Before | After |
| --- | --- | --- |
| Islands Light | <before-light> | <after-light-collapsed> <after-light-expanded> |
| Islands Dark | <before-dark> | <after-dark-collapsed> <after-dark-expanded> |
| 820×700 | <before-narrow> | <after-narrow-expanded> |
| 12 finished, scrolling | <before-twelve> | <after-twelve-expanded> |
| One finished | <before-one> | <after-one-expanded> |
| Chinese | <before-zh> | <after-zh-expanded> |
| Long agent type, 820×700 | <before-longtype> | <after-longtype-expanded> |
| Artificially long label, 820×700 | <before-longlabel> | <after-longlabel-expanded> |

Keyboard and focus, in the app: <after-app-1-collapsed> <after-app-2-find-action> <after-app-3-expanded> <after-app-4-first-conversation> <after-app-5-back-on-row> <after-app-6-tab-second-row> <after-app-7-second-conversation> <after-app-8-back-on-second-row> <after-app-9-chip> <after-app-10-collapsed-by-space>

## Review focus

- Placement. The activity bar used to show only live state; with this chip it stays visible after the work is done. If you'd rather keep it live-only, the list can move to a chip in the session header next to "Compare (N)": mostly the button changes.
- Running-subagent chips are labelled by type, so three parallel `general-purpose` subagents look the same. This PR doesn't change that. Should they show the description?

🤖 Generated with [Claude Code](https://claude.com/claude-code)
```
