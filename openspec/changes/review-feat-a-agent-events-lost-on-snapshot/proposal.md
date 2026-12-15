# События агентов, пришедшие во время загрузки снимка, затираются снимком

Тип — баг. Нашли статическим ревью main. Зависит от тайминга, в приложении не воспроизводили.

## Проблема

1. Окно стартует или пользователь переключает проект. Фронтенд вызывает `connect()` без `resume`, поэтому буфер событий не заводится: `pending = null` (`src/features/agents/store.ts:671`).
2. `subscribeTasks(channel)` вызывает `agent_subscribe` или `agent_subscribe_mobile`. Бэкенд сначала регистрирует sink (`crates/ide-agent/src/lib.rs:1513`, вызов из `crates/ide-host/src/ops/agent.rs:46`) и только потом собирает и возвращает снимок задач. С момента регистрации канал уже может доставлять события.
3. Ответ команды доходит до UI позже части этих событий. На мобильном пути ответ ещё и распаковывается через `DecompressionStream` асинхронно (`store.ts:647-649`), окно от этого шире. Комментарий в `store.ts:670` об этом и говорит: «Events can overtake a compressed snapshot while it is being decoded».
4. Пока снимок в пути, `channel.onmessage` сразу зовёт `onEvent(e)` (`store.ts:675`). Событие `task` пишет новую задачу в `tasks` (`store.ts:1023`), событие `removed` удаляет задачу (`store.ts:1058`).
5. Приходит снимок, и `useAgents.setState({ tasks: new Map(tasks…), entries, … })` целиком заменяет состояние (`store.ts:721-737`). Здесь расходится: изменения из шага 4 пропадают. Смена статуса (running на done), `attention` или удаление, случившиеся в этом окне, не видны до следующего события по той же задаче. Задача, удалённая в этом окне, возвращается из снимка призраком.

Путь с `resume` уже буферизует события в `pending` и проигрывает их после снимка (`store.ts:739-747`). Начальный путь — нет.

Где именно проблема: в `connect()` без `resume` события применяются до снимка, а снимок их затирает.

## Что меняем

- Всегда буферизуем события до прихода снимка (`let pending: AgentEvent[] = []`) и проигрываем их после `setState` со снимком, независимо от `resume`. Перезагрузку `entries` (`refresh`) оставляем только для `resume`, как сейчас.

## Не меняется

- Команды `agent_subscribe` / `agent_subscribe_mobile` и формат снимка.
- Поведение пути с `resume`.

## Критерий проверки

- Юнит-тест: мок `agentSubscribe` до того, как вернуть снимок, вызывает `channel.onmessage` с событием `task`, где у задачи из снимка новый статус. После `connect()` ждём новый статус. Второй тест — то же для `removed`: задачи после `connect()` нет. На текущем коде оба падают (тесты не написаны, не запускали).

## Открытые вопросы

- Событие, отправленное между регистрацией sink и сборкой снимка, старше снимка. Если проиграть его после снимка, задача на миг откатится к более старому состоянию до следующего события. Окно микросекундное, у пути с `resume` та же особенность. Устраивает ли нас это, или сравниваем `updated_ms` перед применением?
- Порядок доставки событий канала относительно ответа команды в Tauri мы не проверяли; опираемся на комментарий в коде и на мобильный путь с распаковкой.

## Текст для GitHub issue

Title: Agents: events that arrive while the initial task snapshot loads are overwritten by the snapshot

**Summary**

On window start or project switch, `connect()` subscribes without buffering. Events delivered before the snapshot reply are applied, then the snapshot `setState` replaces the whole task map, so those updates are lost and a task removed in that window reappears. Found by code reading; timing-dependent, not reproduced.

**Mechanism**

1. `connect()` runs without `resume`, so `pending = null` (`src/features/agents/store.ts:671`).
2. `agent_subscribe` registers the sink first, then builds the snapshot (`crates/ide-agent/src/lib.rs:1513`, called from `crates/ide-host/src/ops/agent.rs:46`). Events can flow from that moment.
3. The command reply reaches the UI after some events. On the mobile path the reply is also decoded asynchronously with `DecompressionStream` (`store.ts:647-649`); the comment at `store.ts:670` notes that events can overtake the snapshot.
4. `channel.onmessage` applies events directly (`store.ts:675`): `task` upserts (`store.ts:1023`), `removed` deletes (`store.ts:1058`).
5. The snapshot arrives and `useAgents.setState({ tasks: new Map(tasks…), … })` replaces the state (`store.ts:721-737`). Changes from step 4 are lost.

The `resume` path already buffers into `pending` and replays after the snapshot (`store.ts:739-747`).

**Expected vs actual**

- Expected: the task list reflects every event, including those that arrived during the snapshot load.
- Actual: status changes, attention flags and removals from that window are lost until the next event for the task; removed tasks come back.

**Proposed fix**

Always buffer (`let pending: AgentEvent[] = []`) and replay `pending` after the snapshot `setState`, regardless of `resume`. Keep the entry reloads resume-only. Open point: an event sent between sink registration and snapshot construction is older than the snapshot; replaying it briefly regresses that task (the resume path has the same property).

**How to verify**

Unit test with a mocked `agentSubscribe` that calls `channel.onmessage` with a `task` event (new status for a task also in the snapshot) before resolving; after `connect()` the new status must be present. Same for `removed`. Expected to fail on current code; tests not written, not run.

## Решение

- Решение: берём с поправкой
- Приоритет: P1, сложность M
- Что поправить в proposal перед apply: буферизовать ранние события на обоих путях (старт без `resume` из `agents/index.ts:133` и resume), загрузку истории оставить только для `resume`. Обязательно обработать ошибку подписки, чтобы активный callback не копил события бесконечно. Сохранить проверки поколения и отмены. Проверить устаревшие `task`, `removed`, `attention`, изменение unread и побочные эффекты повторного применения: `updated_ms` не задаёт общий порядок всех видов событий.
- Порядок и зависимости: независимое P1, можно сразу. Общий файл `src/features/agents/store.ts` (с accessibility-пунктом review-feat-a-minor-fixes работаем в разных функциях и файлах, параллельно можно). Если расширять до backend-протокола, будет конфликт в `crates/ide-agent/src/lib.rs` и `crates/ide-host/src/ops/agent.rs` с review-agents-minor-fixes, review-agents-mcp-settings-main-thread, review-core-sync-commands-main-thread; для frontend-буфера они независимы.
- Не проверено: фактический порядок доставки Tauri, потеря данных на диске.
