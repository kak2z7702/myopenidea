# Разбор: когда работающий субагент не виден над полем ввода

Проверяли 22.12 на ветке `fork-tooling`, dev-сборка этого дерева (`pnpm dev:app`), провайдер Claude (нативный), Claude Code 2.1.353, модель Sonnet 5.5. Код не меняли.

## Итог

Нашли один воспроизводимый случай: субагент закончил, основная сессия будит его через `SendMessage`, он снова работает, а в полосе «Субагенты в работе» его нет. Карточка в ленте при этом показывает «готово». Над полем ввода вообще ничего не видно: фоновая задача этого субагента в `task.background` есть, но её вырезает фильтр `local_agent`. Это гипотеза 1 из постановки, она подтвердилась на приложении.

Гипотезу 2 (карточка «работает», фишки нет) не воспроизвели ни в одном сценарии, в том числе в узком окне 820 px.

## Сценарии

| Сценарий                                                             | Фишка в полосе             | Карточка в ленте | `entries` (тип subagent)   | `task.background`               |
| -------------------------------------------------------------------- | -------------------------- | ---------------- | -------------------------- | ------------------------------- |
| а. Один субагент через Agent на переднем плане                       | есть                       | работает         | `toolu_01UpYC…`: `running` | пусто                           |
| б. Три субагента параллельно в одном сообщении                       | есть, три фишки            | все три работают | A, B, C: `running`         | пусто                           |
| в. Фоновый субагент (`run_in_background: true`)                      | есть                       | работает         | «Фоновый D»: `running`     | `local_agent:a52852435886ee754` |
| г1. Субагент переднего плана закончил, его будят через `SendMessage` | нет                        | готово (галочка) | `toolu_01UpYC…`: `done`    | `local_agent:ab8436d88337b7d8b` |
| г2. Фоновый субагент D закончил, его будят через `SendMessage`       | нет, полосы нет совсем     | готово (галочка) | «Фоновый D»: `done`        | `local_agent:a52852435886ee754` |
| Узкое окно 820×700, два субагента, одно описание длинное             | есть, обе фишки помещаются | работают         | оба `running`              | пусто                           |
| д. `claude-acp`                                                      | не проверяли               |                  |                            |                                 |

Сценарий д не проверили: в списке провайдеров запущенного приложения `claude-acp` нет (есть только `claude`), `claude-agent-acp` в `PATH` не нашли.

Как снимали данные: раз в секунду в webview читали пропсы `SessionComposer` (`task`, `entries`) через React fiber и класс `subagentStrip` в DOM, писали изменения в журнал. В журнале дважды на одну секунду полоса расходилась с пропсами (06:42:47, 06:45:47, оба раза при смене статуса). Это артефакт способа чтения: fiber из DOM-узла может держать прошлые пропсы, а в 06:48:50 тот же сдвиг был в обратную сторону (фишка в DOM уже есть, в пропсах записи ещё нет). На скриншотах расхождений не видели.

Сырой журнал сценария г1 (время UTC):

```
06:42:24 chips:[general-purpose]  sub:[running]  bg:[]                          task:running
06:42:48 chips:[]                 sub:[done]     bg:[]                          task:running
06:42:49 chips:[]                 sub:[done]     bg:[local_agent:ab8436d88337b7d8b] task:running
06:42:50 chips:[]                 sub:[done]     bg:[local_agent:ab8436d88337b7d8b] task:ready
06:43:51 chips:[]                 sub:[done]     bg:[]                          task:ready   ← возобновлённый субагент закончил
```

С 06:42:49 до 06:43:51 субагент выполнял `sleep 60`, а над полем ввода не было ничего. В диалоге субагента в это время заголовок «Готово», а в его ленте уже идёт `sleep 60` (скриншот `g-resumed-subagent-dialog.jpg`).

## Что шлёт Claude Code при возобновлении

Запускали `claude -p --input-format stream-json --output-format stream-json --verbose` в `/tmp/subagents-research/run{1,2,3}`, сырой вывод в `raw.jsonl` там же. Строки ниже из `run3/raw.jsonl`, поля `uuid`, `session_id`, `written_at`, `usage` убраны.

Первый запуск субагента через `Agent` (`toolu_01BDBUgowe6sVSH25Q9DDmsx`), для сравнения из `run2`:

```
{"type":"system","subtype":"task_started","task_id":"a273a751467437ef5","tool_use_id":"toolu_0111wpxgptSeMDTdV2prperd","is_backgrounded":false,"task_type":"local_agent","accepts_messages":true,"wakes_on_message":true, ...}
...
{"type":"system","subtype":"task_notification","task_id":"a273a751467437ef5","tool_use_id":"toolu_0111wpxgptSeMDTdV2prperd","status":"completed","summary":"one"}
```

Возобновление через `SendMessage` (`run3`, строки 63–102):

```
63  assistant parent=null  tool_use {"id":"toolu_013sZkypQqzJULUdsEStpfaz","name":"SendMessage","input":{"to":"ae9e8d48176f3e920", ...}}
67  {"type":"system","subtype":"background_tasks_changed","tasks":[{"task_id":"ae9e8d48176f3e920","task_type":"local_agent","subagent_type":"general-purpose","description":"Sleep 3 test","accepts_messages":true,"wakes_on_message":true, ...}]}
68  {"type":"system","subtype":"task_started","task_id":"ae9e8d48176f3e920","tool_use_id":"toolu_013sZkypQqzJULUdsEStpfaz","is_backgrounded":true,"task_type":"local_agent", ...}
69  user parent=null  tool_result for toolu_013sZkypQqzJULUdsEStpfaz, tool_use_result={"success":true,"message":"Resuming agent ae9e8d4","resumedAgentId":"ae9e8d48176f3e920","revivedAgentId":"ae9e8d48176f3e920", ...}
71  assistant parent=toolu_01BDBUgowe6sVSH25Q9DDmsx  tool_use Bash {"command":"sleep 6"}
95  result   (ход основной сессии закончился, субагент ещё работает)
96  {"type":"system","subtype":"task_started","task_id":"bj932uqth","owned_by_subagent":true,"tool_use_id":"toolu_01SaTzUxFek17YtSUkD1U2QC","parent_task_id":"ae9e8d48176f3e920","task_type":"local_bash", ...}
99  assistant parent=toolu_01BDBUgowe6sVSH25Q9DDmsx  text "two"
100 {"type":"system","subtype":"task_updated","task_id":"ae9e8d48176f3e920","patch":{"status":"completed", ...}}
101 {"type":"system","subtype":"task_notification","task_id":"ae9e8d48176f3e920","tool_use_id":"toolu_013sZkypQqzJULUdsEStpfaz","status":"completed","summary":"two","summary_is_report":true}
102 {"type":"system","subtype":"background_tasks_changed","tasks":[]}
```

Что из этого следует:

- Нового `tool_use` `Agent` при возобновлении нет.
- `task_started` и `task_notification` возобновлённого прогона несут `tool_use_id` вызова `SendMessage`, а не исходного `Agent`. `task_id` тот же, что при первом запуске.
- Сообщения возобновлённого субагента идут с `parent_tool_use_id` исходного `Agent`.
- Возобновлённый субагент всегда фоновый (`is_backgrounded: true`), даже если первый запуск был на переднем плане. Основная сессия заканчивает ход, не дожидаясь его, и он попадает в `background_tasks_changed` как `local_agent`.
- Фоновый запуск через `Agent` с `run_in_background: true` (`run2`, строки 95–101 и 147): `task_started` с `tool_use_id` самого `Agent` и `is_backgrounded: true`, результат инструмента `{"isAsync":true,"status":"async_launched"}`, завершение `task_notification` с тем же `tool_use_id`. Этот путь транслятор разбирает правильно, в приложении сценарий в работает.

В транскриптах `~/.claude/projects/` system-события не пишутся, поэтому брали вывод stream-json напрямую. В фикстурах `crates/ide-agent/tests/fixtures/claude/` возобновления через `SendMessage` нет.

## Где причина

По шагам, сценарий г1, время UTC 22.12:

1. 06:42:47. Claude Code шлёт результат `Agent` для `toolu_01UpYC…`. Транслятор `on_tool_result` вызывает `finish_child` (`crates/ide-agent/src/native/claude/translate.rs:376`), тот ставит `child.done = true` (`translate.rs:399`) и шлёт `subagent_update` со `state: idle`. Карточка становится `done`, фишка уходит. Это верно.
2. 06:42:49. Основная сессия вызывает `SendMessage`. Транслятор показывает его как обычный инструмент (`on_tool_use`, `translate.rs:297–304`), записи субагента это не касается.
3. Тот же момент. Claude Code шлёт `background_tasks_changed` со списком из одного `local_agent`. Транслятор передаёт его как есть (`translate.rs:475–481`), задача кладёт его в `task.background`.
4. Тот же момент. Claude Code шлёт `task_started` с `tool_use_id` вызова `SendMessage`. Здесь проблема: транслятор ищет субагента по `tool_use_id` (`translate.rs:427–428`, `self.children.get_mut(&tool_use)`), под id `SendMessage` субагента нет, и он уходит в ветку обычного инструмента (`translate.rs:432–435`): шлёт `tool_call_update` со статусом `in_progress` для карточки `SendMessage`. Запись субагента остаётся `done`, `done` нигде не сбрасывается, `subagent_update` со `state: running` не уходит.
5. 06:42:50–06:43:51. Субагент работает. Его сообщения приходят с `parent_tool_use_id` исходного `Agent`, `owner` (`translate.rs:94`) находит запись в `children` (там нет проверки `done`) и отдаёт их в сессию субагента. Поэтому в диалоге субагента видно `sleep 60` под заголовком «Готово».
6. Тот же интервал. Фронтенд: `WorkingSubagents` (`src/features/agents/session/toolEntries.tsx:778`) берёт только записи `running` и `needsInput`, запись `done`, фишки нет. `ActivityBar` (`src/features/agents/session/SessionComposer.tsx:316–319`) не показывает и фоновую задачу: `background` фильтрует `kind !== "local_agent"`, потому что рассчитывает, что у субагента есть своя фишка. Условие `hasAnything` ложно, полосы нет совсем. Тот же фильтр в `src/features/agents/model.ts:116–117` (`backgroundTasks`).
7. 06:43:51. Claude Code шлёт `task_notification` с `tool_use_id` вызова `SendMessage`. Условие ветки (`translate.rs:456`, `self.children.get(&tool_use)`) снова не находит субагента, событие пропадает. Ответ «two» в карточку субагента не попадает, его видно только в ответе основной сессии. Потом `background_tasks_changed` с пустым списком.

Ещё одно следствие того же места, по коду, на приложении не проверяли: если возобновлённый субагент попросит разрешение, `session_of_agent` (`crates/ide-agent/src/native/claude/mod.rs:1374`) найдёт его сессию по `agent_id`, но `child_state` (`translate.rs:488`) отбросит запись с `done`, и статус `needsInput` не уйдёт. Фишки не будет и в этом случае.

Где именно проблема: шаг 4. Транслятор связывает `task_started` и `task_notification` с субагентом только по `tool_use_id`, а при возобновлении через `SendMessage` там id самого `SendMessage`. Связать можно по `task_id`: он совпадает с первым запуском и уже лежит в `agent_ids` (`translate.rs:431`). Тогда на шаге 4 запись возвращается в `running` (сброс `done`, `subagent_update` со `state: running`), на шаге 7 закрывается через `finish_child`. Фронтенд-фильтр `local_agent` после этого прав.

## Что заметили попутно

Это не про видимость фишки, на решение не влияет, но может пригодиться:

- В сценарии г1 основная сессия после уведомления о возобновлённом субагенте сделала ещё один ход и дописала ответ «…one и two…» в то же сообщение, а статус задачи всё это время оставался `ready` (журнал, 06:42:50–06:43:51, и скриншот `g-after-resume-finished.jpg`). Причину не разбирали.
- Фишки подписаны типом субагента (`subagentTitle`), а не описанием. Три параллельных `general-purpose` дают три одинаковые фишки «general-purpose» (`b-parallel-running.jpg`).
- Задача «Фоновый субагент с ожиданием 120 с…» от 11.12, открытая в приложении, показывает субагента завершённым через 11 с, хотя он должен был ждать 120 с. Сессию не разбирали, к сценариям выше она не относится.

## Не проверяли

- Провайдер `claude-acp`: в приложении его нет.
- Разрешение от возобновлённого субагента (статус `needsInput`): только по коду.
- Перезапуск задачи и чтение сохранённой истории (`on_history_user`) с возобновлённым субагентом.
- Islands Dark и другие темы: вёрстку не меняли, смотрели только видимость.

## Файлы

Скриншоты (в репо не коммитим):

- `/tmp/subagents-research/a-foreground-running.jpg`: сценарий а, фишка есть.
- `/tmp/subagents-research/b-parallel-running.jpg`: сценарий б, три фишки.
- `/tmp/subagents-research/v-background-running.jpg`: сценарий в, фишка есть.
- `/tmp/subagents-research/g-resumed-running.jpg`: сценарий г1, субагент работает, карточка с галочкой, полосы нет.
- `/tmp/subagents-research/g-resumed-subagent-dialog.jpg`: диалог того же субагента, заголовок «Готово», внутри идёт `sleep 60`.
- `/tmp/subagents-research/g-after-resume-finished.jpg`: после завершения возобновлённого прогона.
- `/tmp/subagents-research/g2-background-resumed-running.jpg`: сценарий г2, полосы нет.
- `/tmp/subagents-research/narrow-820-running.jpg`: окно 820×700, две фишки помещаются.

Сырые данные stream-json: `/tmp/subagents-research/run1/raw.jsonl`, `run2/raw.jsonl`, `run3/raw.jsonl`. Скрипты, которыми их снимали и печатали: `/tmp/subagents-research/scripts/drive.py`, `show.py`.

## Вторая волна

Проверяли 22.12 с 06:55 до 07:10 UTC, та же ветка `fork-tooling`, dev-сборка этого дерева (`pnpm dev:app`), Claude Code 2.1.353, Sonnet 5.5. Код не меняли: `git diff -- src crates` до и после совпадает по md5 (`2cd2d4a2…`, в нём только чужой `crates/ide-lsp/benches/did_change.rs`).

Основной прогон в приложении: задача «Тест разрешений субагента» (`9482cf07b9ba4bff921267e666c3c638`), режим Default. Субагент «Проба разрешения» (`toolu_01YN45wD5oXDuWpTdqVt5L5y`, task_id `a0416be8d5af9e702`) первый раз отвечает без инструментов, потом его будят через `SendMessage` ещё четыре раза. Сырые данные лежат в `/tmp/subagents-research/wave2/`, список в конце раздела.

Оговорка про разрешения: два запроса (06:59 и 07:08) кто-то подтвердил кнопкой «Разрешить для этого сеанса» за 4–30 секунд, и это были не мы. Мы на кнопки не нажимали. Кто это сделал, не знаем. В это время к той же сессии MCP-моста могла быть подключена ещё одна сессия Claude: процесс `mcp-server-tauri` другой сессии был запущен. На выводы это не влияет: важно, куда пришёл запрос и что при этом видно, а не кто на него ответил.

### 1. Повторное открытие вкладки и перезапуск

Закрыли и снова открыли вкладку (проверили). В 07:01:20 закрыли вкладку (⌘W) и открыли задачу снова (`openTask`), пока разбуженный субагент выполнял `sleep 120`. Видно то же, что до закрытия: карточка «готово», ответ «one» от первого захода, фишки нет, в `task.background` лежит `local_agent:a0416be8d5af9e702`, в ленте субагента `sleep 120` в статусе `running`. Скриншот `p4-reopened-while-running.jpg`. Вкладка ничего не перечитывает: `SessionEditor.tsx:96–97` грузит записи только когда их нет в сторе, а пока задача жива, стор держат события.

Перезапустили приложение посреди возобновлённого прогона (проверили), по шагам, время UTC:

1. 07:00:53. Основная сессия будит субагента через `SendMessage`, он запускает `sleep 120`. Карточка «готово», фишки нет (та же ошибка, что в первой волне).
2. 07:01:34. Мы останавливаем dev-приложение (`kill -TERM` бинарника), процесс `claude` задачи уходит вместе с ним.
3. Перезапуск. IDE читает задачу из своего хранилища (`History::read`, `crates/ide-agent/src/lib.rs:921–930`) и вызывает `settle` (`conversation.rs:216–227`). `settle` переводит в `cancelled` только записи субагентов со статусом `running`/`needsInput` (`timeline.rs:338–350`). У нашего статус `done`, поэтому он остаётся «готово». Внутри его ленты незавершённый `sleep 120` становится `failed` (`end_turn` его ленты).
4. 07:02:32. Видно: карточка «готово», ответ «one» (ответа «two» с первого возобновления там тоже нет), задача `ready`, флага `interrupted` нет. В ленте субагента `sleep 120` красный. Скриншот `p5-after-restart-midrun.jpg`. Здесь проблема: прерванный перезапуском прогон нигде не отмечен как остановленный, а по карточке выглядит законченным.

Ту же картину видно на задаче первой волны «Тест субагента и SendMessage». Приложение с тех пор перезапускалось, и после перезапуска у карточек «Тест sleep 40» и «Фоновый D» ответы первого захода («one», «D»). В сохранённой ленте субагента при этом есть и второй заход: `sleep 60` и ответ «two»/«E». Файл задачи: `~/Library/Application Support/ai.l0ng.openidea.dev.w15e621d2b9412bdf/agents/15e621d2b9412bdf/543a748fee9b48e492f5ba653190126a.json`.

Ещё одно наблюдение (проверили): сообщения, которыми основная сессия будит субагента, в его ленту не попадают. В ленте субагента есть только первый промпт (`message`, incoming), дальше сразу инструменты второго захода. Claude Code пишет такое сообщение в транскрипт субагента пользовательской строкой «The coordinator sent a message while you were working: …» с `parent_tool_use_id` исходного `Agent`. В stream-json мы его не видели, транслятор его тоже не показывает.

Как воспроизводится история, по коду:

- Для задач, которые IDE сохранила сама, воспроизведение истории Claude не используется. На следующем сообщении после перезапуска или выгрузки IDE делает `session/load` (`lib.rs:7520–7533`), драйвер Claude проигрывает транскрипт (`replay`, `native/claude/mod.rs:974–1001`), но эти обновления задача отбрасывает, пока стоит `replaying` (`lib.rs:8195–8203`). Исключение — `adopts_replay`, импорт чужой записанной сессии. Лента и карточки после перезапуска берутся из файла задачи.
- `replay` всё равно заполняет состояние транслятора нового процесса. Он передаёт в транслятор все записи главной цепочки с `parent_tool_use_id: null`, поэтому tool_use `Agent` создаёт запись в `children`, а его tool_result закрывает её через `finish_child`. Фоновый `Agent` (`async_launched`) не закрывается, и `stop_children` в конце `replay` (`mod.rs:994`) переводит его в `cancelled`. Для импорта это значит: фоновый субагент, который давно успешно закончил, после импорта показан остановленным. На приложении это не проверяли.
- `agent_ids` после `replay` пуст: его заполняет только `task_started` (`translate.rs:431`), а system-событий в транскрипте нет. Последствия в пункте 2.

Что Claude Code пишет в транскрипт `~/.claude/projects/<проект>/<session>.jsonl` (проверили на транскрипте задачи, копия `ide-task-transcript.jsonl`):

- `system`-событий `task_started`, `task_notification`, `task_updated`, `background_tasks_changed` в транскрипте нет. В транскрипте есть только `system` с `subtype: stop_hook_summary`.
- Уведомление о завершении субагента записано обычным пользовательским сообщением со строкой `<task-notification>` и `origin.kind: "task-notification"`. Внутри: `<task-id>`, `<tool-use-id>` (id вызова `SendMessage`, которым его будили), `<status>`, `<summary>`, `<result>` (ответ субагента, например «two»), `<usage>`. При воспроизведении `is_turn_start` его отбрасывает (`history.rs:182`), `on_user` строку без `history` тоже игнорирует: в ленте его нет.
- После перезапуска Claude Code сам дописывает уведомление без `<tool-use-id>`: `<status>stopped</status>`, «Background agent "Resuming agent a0416be" didn't finish before the previous session ended» (строка 102).
- tool_use `SendMessage`: `input.to` — task_id субагента. Его tool_result: `toolUseResult.resumedAgentId` / `revivedAgentId`.
- tool_result исходного `Agent`: `toolUseResult.agentId` — тот же task_id. Так связываются task_id и id `Agent`.
- `<session>/subagents/agent-<task_id>.meta.json`: `toolUseId` исходного `Agent`, `description`, `agentType`, `finished`. Рядом `agent-<task_id>.jsonl` — полная лента субагента со всеми заходами (копия `ide-task-subagent.jsonl`).

Поэтому историю возобновлений можно восстановить из транскрипта без system-событий. Связка task_id и субагента: `toolUseResult.agentId` у `Agent` или `meta.json`. Был ли заход: tool_use `SendMessage` с `to`, равным task_id, и его tool_result с `resumedAgentId`. Чем закончился: пользовательская строка `<task-notification>` с тем же `<task-id>` и `<tool-use-id>` вызова `SendMessage`, из неё берутся статус и `<result>`. Заход, у которого такой строки нет, не закончился. Если после него идёт уведомление `stopped` без `<tool-use-id>`, его оборвал конец процесса.

Странность Claude Code (проверили, на решение не влияет): после перезапуска возобновлённый заход с `sleep 120` дал два итога. Сначала уведомление `stopped`, через 7 с запись «completed», `<result>three</result>`, `duration_ms: 122024` с `tool-use-id` третьего `SendMessage` (строка 140). В ленте субагента у `sleep 120` при этом стоит «[Tool call interrupted: the session ended…]». Похоже, Claude Code при оживлении дописывает итог старого прогона. Не разбирали.

### 2. Запрос разрешения от разбуженного субагента

Проверили три случая.

До перезапуска, процесс тот же, по шагам, время UTC:

1. 06:58:57. Субагент отвечает «one». Транслятор при `task_started` первого захода положил в `agent_ids` связку `a0416be8d5af9e702` → `toolu_01YN…`, по tool_result `Agent` запись стала `done`.
2. 06:59:03. Основная сессия будит его через `SendMessage`, он просит `touch … && sleep 45`.
3. 06:59:05. `can_use_tool` (`native/claude/mod.rs:1365–1376`) находит сессию субагента через `session_of_agent` по `agent_id`. Это видно по подписи запроса: «general-purpose: Run touch …». Подпись ставит `labelled` (`lib.rs:8455–8461`) только когда `sessionId` запроса — сессия субагента. `child_state(&session, true)` возвращает `None`, потому что запись `done` (`translate.rs:488`). Здесь проблема: `subagent_update` со `state: requires_action` не уходит. Запрос виден над полем ввода основной сессии («Claude Code хочет выполнить команду», кнопки), карточка «готово», фишки нет. Скриншот `p1-after-send.jpg`.
4. Ход основной сессии закончился раньше ответа. Запрос субагента не отменился: `end_turn` задачи отменяет только запросы с `session = None` (`lib.rs:8596–8604`).

После перезапуска приложения, по шагам:

1. 07:02:4x. Мы пишем в задачу. IDE запускает новый процесс `claude`, `session/load`, `replay`. В `children` запись субагента появилась из транскрипта, `agent_ids` пуст.
2. Основная сессия вызывает `SendMessage`, Claude Code оживляет субагента (`revivedAgentId`). Его сообщения идут с `parent_tool_use_id` исходного `Agent` и попадают в его ленту: на карточке растёт счётчик инструментов.
3. 07:02:51. Субагент просит `touch …/perm-probe2.txt && sleep 30`. `session_of_agent` не находит `agent_id` и отдаёт основную сессию. Здесь проблема: запрос приходит без подписи «general-purpose:» и считается запросом основной сессии.
4. Ход основной сессии к этому моменту уже закончился. `end_turn` отменяет запросы основной сессии, и запрос сразу получает «Отменено». Субагенту приходит «The user cancelled this request», он отвечает отказом. Пользователь кнопок не видел. Скриншот `p6-resume-after-restart.jpg`, журнал `monitor.log`, 07:02:53.

После выгрузки процесса по IDLE_RELEASE:

1. 07:08:26. Через 5 минут простоя процесса `claude` этой задачи нет (проверили `ps`).
2. 07:08:31. Новое сообщение, процесс поднимается так же, как после перезапуска.
3. 07:08:37. Запрос субагента снова приходит без подписи и ставит всей задаче статус `needsInput`. На этот раз ход основной сессии ещё шёл, поэтому запрос не отменился и висел над полем ввода, пока на него не ответили. Фишки нет, карточка «готово». После этого субагент ответил «five», на карточке ответ по-прежнему «one». Скриншот `p7-after-release-revived.jpg`.

Где проблема: запрос разбуженного субагента идёт в его сессию, только пока жив процесс, который видел его `task_started`. После перезапуска или выгрузки он идёт в основную сессию. Отменится ли он, зависит от гонки с концом хода основной сессии. Фишки `needsInput` нет ни в одном из трёх случаев. Закрыть это можно в том же месте, что и основную ошибку: при `task_started` по `task_id` сбрасывать `done`, а `agent_ids` заполнять и при `replay`, из `toolUseResult.agentId` tool_result `Agent`.

### 3. Повторные возобновления (stream-json, проверили)

Один субагент, два возобновления подряд (`run-twice/raw.jsonl`, разбор в `run-twice/show.txt`):

```
29  task_started       task_id=ab2460126d32e7423 run_id=0mxycpkvp-f6f43aab tool_use_id=toolu_01GmKJ…(Agent)       is_backgrounded=false
43  task_notification  task_id=ab2460126d32e7423 run_id=0mxycpkvp-f6f43aab tool_use_id=toolu_01GmKJ…(Agent)       completed "one"
44  user tool_result для toolu_01GmKJ… (Agent)
66  task_started       task_id=ab2460126d32e7423 run_id=0mxycppv1-f4e864c1 tool_use_id=toolu_01Eh2z…(SendMessage 1) is_backgrounded=true
93  task_notification  task_id=ab2460126d32e7423 run_id=0mxycppv1-f4e864c1 tool_use_id=toolu_01Eh2z…              completed "two"
126 task_started       task_id=ab2460126d32e7423 run_id=0mxycpvkf-e6b11b0f tool_use_id=toolu_015v7T…(SendMessage 2) is_backgrounded=true
147 task_notification  task_id=ab2460126d32e7423 run_id=0mxycpvkf-e6b11b0f tool_use_id=toolu_015v7T…              completed "three"
```

`task_id` один на все заходы. `run_id` у каждого захода свой и совпадает у пары `task_started`/`task_notification`. Сообщения всех заходов идут с `parent_tool_use_id` исходного `Agent`. У первого захода переднего плана `task_notification` приходит до tool_result `Agent`, транслятор её пропускает (`background == Some(false)`, `translate.rs:456`).

Два субагента, оба разбужены в одном сообщении (`run-parallel2/raw.jsonl`, `run-parallel2/show.txt`). Первый прогон `run-parallel` оборвался раньше, чем закончил A: скрипт `drive.py` выходит после N-го `result`. Поэтому сняли ещё раз скриптом `wave2/scripts/drive_until.py`, который читает вывод заданное время.

```
88  task_started       task_id=a6781d315016ec193 (A) run_id=0mxycqncq-9d8fab36 tool_use_id=toolu_01E1J9…(SendMessage → A)
108 task_started       task_id=af664174d4d6d5ea8 (B) run_id=0mxycqnu1-3404aafc tool_use_id=toolu_013mZ3…(SendMessage → B)
136 task_notification  task_id=af664174d4d6d5ea8 (B) run_id=0mxycqnu1-…        tool_use_id=toolu_013mZ3…   "beta2"
155 task_notification  task_id=a6781d315016ec193 (A) run_id=0mxycqncq-…        tool_use_id=toolu_01E1J9…   "alpha2"
```

Путаницы нет: у каждого события свой `task_id`, `tool_use_id` своего `SendMessage` и `run_id` своего захода. B закончил раньше A, порядок уведомлений не совпадает с порядком запуска. Связь по `task_id` через `agent_ids` работает и здесь.

В приложении субагента «Проба разрешения» будили четыре раза (`ide-task-transcript.jsonl`, строки 55, 83, 114). `task_id` всё время `a0416be8d5af9e702`, в том числе после перезапуска и после выгрузки процесса.

### 4. Другие провайдеры (только по коду, не запускали)

- Codex (`native/codex/mod.rs`). Субагент — отдельный тред с постоянным id. Запуск идёт через `spawned` (`1384–1418`): `collabAgentToolCall`/`spawnAgent`, `subAgentActivity`, `thread/started` с `parentThreadId`. Каждый `turn/started` треда-ребёнка шлёт родителю `subagent_update` `running` (`1210–1219`), каждый `turn/completed` шлёт `idle` с причиной (`1446–1505`) и ответ. Поэтому если Codex продолжит тред-ребёнка новым ходом, карточка снова станет «работает». Отдельного разбора «разбудить ребёнка» в коде нет, он и не нужен. Неактивный, но продолжаемый субагент у Codex по смыслу есть (тред жив), но в отличие от Claude карточка вернётся в работу сама.
- Cursor ACP. В `fork-tooling` разбора дочерних агентов Cursor нет. Он есть в `upstream/main` (`crates/ide-agent/src/acp/mod.rs`, `translate_air_subagent`): `subagent_spawned` становится `subagent_update` `running`, `subagent_state_update` с `completed`/`failed`/`cancelled`/`disconnected` — `idle` с причиной. Другие состояния отбрасываются (`_ => return None`). Ключ — `subagentSessionId`. Возобновления в коде нет. Если Cursor пришлёт для того же ребёнка `running`, его тоже отбросят, и карточка «работает» не вернётся. Шлёт ли Cursor такое, не знаем.
- Прочие ACP-агенты. Стандартный `subagent_update` с `sessionId` и `state` проходит без перевода (`conversation.rs:100–113`, `timeline.rs:241–287`). `running` после `idle` карточка принимает: `ended_ms` сбрасывается, статус меняется. То есть возобновление по ACP поддержано, если агент сам его сообщает.
- Copilot (`native/copilot/translate.rs:140–160`, `205–222`, `240–275`). Шлёт `subagent_update` с полями `subagentId`, `status`, `reply`, а `Conversation::apply` читает только `sessionId` и `state` (`conversation.rs:101`). По коду карточки Copilot не появляются вообще: `subagentId` больше нигде не читается (grep по `crates/`). Не проверяли, отдельная ошибка вне этой задачи.
- `upstream/main` в местах этой ошибки совпадает с `fork-tooling`. `translate.rs` отличается только `usage_limits`. Фильтр `local_agent` и `WorkingSubagents` в `SessionComposer.tsx` такие же.

### 5. Состояния неактивного субагента

| Состояние                             | Откуда                                                                                                           | Что видит пользователь сейчас                                                                                            | Можно ли продолжить                                                                                                                                                                                                                                                                                                        |
| ------------------------------------- | ---------------------------------------------------------------------------------------------------------------- | ------------------------------------------------------------------------------------------------------------------------ | -------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| Закончил, Claude                      | tool_result `Agent` или `task_notification` → `finish_child` `end_turn`                                          | карточка «готово» с ответом, фишки нет                                                                                   | да. В `task_started` у Claude `accepts_messages: true`, `wakes_on_message: true`. Основная сессия будит его `SendMessage` (поля `canContinueAgent` в stream-json нет, его роль играют эти два). Пользователь сам разбудить не может: в окне субагента «Subagents take their instructions from the agent that started them» |
| Закончил, разбужен и работает         | `task_started` с id `SendMessage`                                                                                | карточка «готово», фишки нет, фоновая задача скрыта фильтром `local_agent`; новый ответ не попадает на карточку          | уже работает                                                                                                                                                                                                                                                                                                               |
| Отменён                               | `task_notification` `killed`/`stopped`/`cancelled`, кнопка «Стоп» субагента, `stop_children` при выходе процесса | карточка «остановлен», фишки нет                                                                                         | по Claude: проверяли только косвенно. После перезапуска Claude Code сам советует «Send it another message with SendMessage to resume it», то есть да                                                                                                                                                                       |
| Упал                                  | tool_result `Agent` с `is_error`, `task_notification` `failed`                                                   | карточка с ошибкой                                                                                                       | по коду Claude Code тот же `SendMessage`, не проверяли                                                                                                                                                                                                                                                                     |
| Процесс выгружен по IDLE_RELEASE      | `release_when_idle`, `lib.rs:6779–6813`, 5 мин                                                                   | ничего не меняется: выгрузка ждёт фоновые задачи и запускается только когда их нет, карточки к этому моменту уже закрыты | да, проверили: Claude Code оживляет субагента из транскрипта. Но запросы разрешений после этого идут в основную сессию (пункт 2)                                                                                                                                                                                           |
| Процесс перезапущен, субагент работал | `on_exit` → `stop_children` (только не `done`), после перезапуска `settle` (только `running`/`needsInput`)       | обычный работающий: «остановлен». Разбуженный (`done`): «готово», хотя прогон оборван                                    | да, проверили: тот же `SendMessage`                                                                                                                                                                                                                                                                                        |

### 6. Где в интерфейсе уже перечисляются субагенты (по коду)

- Фишки «Субагенты в работе»: `WorkingSubagents`, `src/features/agents/session/toolEntries.tsx:776–797`. Только `running`/`needsInput`, подпись `subagentTitle` (тип, иначе описание, `model.ts:67`), всплывающая подсказка — последний инструмент. Рисует её `ActivityBar` (`SessionComposer.tsx:460`).
- Готовый образец «чип + выезжающий список»: `BackgroundTasks` в `SessionComposer.tsx:1018–1075`. Если задач больше одной, видна одна кнопка «Background tasks · N running» (`aria-expanded`, шеврон), по нажатию выезжает `activityDrawer` со строками (иконка, описание, время, кнопка «Стоп»). Одну задачу показывает сразу строкой. Сюда же можно добавить «Субагенты · N», список неактивных и кнопку открытия. Фильтр `local_agent` в `SessionComposer.tsx:319` и `model.ts:116–117` (`backgroundTasks`) сейчас прячет фоновую задачу субагента, рассчитывая на его фишку.
- Карточки в ленте: `SubagentCard`, `toolEntries.tsx:600`, по одной на запуск, в том месте ленты, где его запустили. Других списков всех субагентов задачи нет. В `SessionHeader.tsx` и в списке задач окна Agents (`AgentList.tsx`, `AgentsView.tsx`) субагентов нет (grep `subagent` по этим файлам пуст). Счётчик `subagents` есть только в сводке хода (`timeline.ts:41`).
- Открытие диалога: `openSubagent` (`SessionEditor.tsx:107`) добавляет id в `path` (`SessionEditor.tsx:81`). Открытая лента субагента — `path.at(-1)`, записи грузятся `loadEntries(task, subagent)` (IPC `agent_entries`). Сверху `SubagentBar` (`SessionEditor.tsx:230–283`): «Назад», хлебные крошки по `path`, статус карточки, «Стоп», если субагент работает и `cancellable`. Поле ввода в окне субагента заменено текстом «Subagents take their instructions…».
- Вложенные субагенты поддержаны моделью и интерфейсом. `Conversation` хранит у каждого субагента `parent` (`conversation.rs:73`), карточка вложенного лежит в ленте родителя-субагента. `cards` в `SessionEditor.tsx` ищет каждую карточку в ленте предыдущего элемента `path`, крошки показывают всю цепочку. У Codex вложенность бывает (`spawned` от треда-ребёнка). У Claude транслятор её допускает: `owner` отдаёт сессию субагента, `Agent` внутри субагента создаёт ребёнка с `parent` = субагент. Видели ли такое у Claude Code, не знаем, `spawn_depth` в `task_started` на это намекает. Фишки и будущий список над полем ввода основной сессии берут только записи основной ленты, вложенных там не будет.

### Файлы второй волны

- `/tmp/subagents-research/wave2/p1-after-send.jpg`: запрос разрешения разбуженного субагента над полем ввода основной сессии, карточка «готово», фишки нет.
- `p2-after-permission.jpg`: после ответа на запрос.
- `p3-resume2-sent.jpg`: третий заход (`sleep 120`) идёт, фишки нет.
- `p4-reopened-while-running.jpg`: после закрытия и открытия вкладки во время прогона.
- `p5-after-restart-midrun.jpg`: после перезапуска посреди прогона.
- `p6-resume-after-restart.jpg`: запрос после перезапуска без подписи, сразу «Отменено».
- `p7-after-release-revived.jpg`: после выгрузки процесса и нового захода.
- `monitor.log`: журнал наблюдателя в webview.
- `ide-task-transcript.jsonl`, `ide-task-subagent.jsonl`: копии транскрипта задачи и ленты субагента из `~/.claude/projects/`.
- `run-twice/`, `run-parallel/`, `run-parallel2/`: `raw.jsonl` и разбор `show.txt`.
- `scripts/drive_until.py`: вариант `drive.py`, который читает вывод заданное время.
- `dev.log`, `dev2.log`: логи dev-приложения до и после перезапуска.

## Третья волна

Снимали 22.12 с 07:33 до 07:36 UTC, Claude Code 2.1.353, `--model sonnet`, без приложения: сырой stream-json при работе над design. Запросы разрешений шли через `--permission-prompt-tool stdio`, так же как в драйвере IDE. Данные и скрипты: `/tmp/subagents-research/wave3/` (`self`, `perm`, `restart`, `scripts`).

### Субагент продолжает сам, без SendMessage

`self/raw.jsonl`: фоновый субагент запустил `sleep 20` в фоне и закончил ход ответом «waiting». Когда команда завершилась, Claude Code сам запустил его снова.

```
13 task_started       task_id=a626800c43506e54a run_id=0mxydzxd1-3993137d tool_use_id=toolu_012o4j…(Agent) is_backgrounded=true
25 task_notification  task_id=a626800c43506e54a run_id=0mxydzxd1-3993137d tool_use_id=toolu_012o4j…(Agent) completed "waiting"
34 task_started       task_id=a626800c43506e54a run_id=0mxye0edy-8c6712c7 tool_use_id=toolu_012o4j…(Agent) is_backgrounded=true
37 task_notification  task_id=a626800c43506e54a run_id=0mxye0edy-8c6712c7 tool_use_id=toolu_012o4j…(Agent) completed "finished"
```

Здесь `tool_use_id` у обоих заходов одинаковый, исходного `Agent`. Различает их только `run_id`. По коду транслятор теряет и этот заход: запись он находит, но `done` не сбрасывает, поэтому карточка остаётся «готово», а второе уведомление отбрасывает `finish_child`. В приложении этот сценарий не проверяли.

### Запрос разрешения от разбуженного субагента

`perm/raw.jsonl` (тот же процесс) и `restart/raw.jsonl` (новый процесс, `--resume`). В обоих порядок один: `task_started` нового захода (строки 25 и 13), сообщение субагента с вызовом Bash (30 и 16), `can_use_tool` с `agent_id`, равным `task_id` (32 и 18). Запроса раньше `task_started` не видели.

### Остановка разбуженного субагента

`restart/raw.jsonl`, строка 22: на `stop_task` Claude Code прислал `task_notification` со `status: "stopped"`, `run_id` захода и `tool_use_id` его `SendMessage`. После него пришли ещё результат прерванного Bash и строка «[Request interrupted by user for tool use]».

Уведомления `stopped` без `tool_use_id` в stream-json после перезапуска не увидели: в этом прогоне прошлый заход закончился штатно. Знаем о нём только из транскрипта второй волны.

### Что показали локальные транскрипты

Посчитали по `~/.claude/projects/*/*.jsonl` на этой машине, смотрели только структуру записей:

- Результаты `Agent`: 1880 `async_launched`, 33 `completed`, 21 `teammate_spawned`, 16 с ошибкой. `agentId` есть во всех, кроме ошибок.
- Уведомления о субагентах без `<tool-use-id>` обычны: 833 пользовательские строки и 232 вложения `queued_command`. Большинство со статусом `completed`. Есть ли у них `tool_use_id` в stream-json, по транскриптам не узнать.
- Уведомление приходит в двух видах: пользовательской строкой с `origin.kind: "task-notification"` и вложением `queued_command`.
- У всех 54 записей `compact_boundary` `parentUuid` равен `null`, связь лежит в `logicalParentUuid`.
- Вложенные субагенты у Claude Code бывают: `parentAgentId` есть в 73 из 2009 файлов `subagents/*.meta.json`.

### Поправка про Copilot

Вывод второй волны про Copilot верен для `fork-tooling`. В `upstream/main` (`bcf69052b`) он шлёт `sessionId` и `state`: исправили в #9883.
