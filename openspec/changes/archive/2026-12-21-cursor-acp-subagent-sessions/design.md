# Design

## Context

Мотивация — в `proposal.md`. Наблюдаемое поведение — в `specs/agent-subagent-sessions/spec.md`.

Сейчас:

- Cursor подключается как ACP-агент: `Driver::Acp`, команда `cursor-agent acp` (`crates/ide-agent/src/provider.rs`). Ответ `initialize` установленного CLI — форма v1 (`agentCapabilities`, без поля `info`), поэтому `Dialect` считает поколение 1.
- `client_capabilities()` в `crates/ide-agent/src/acp/mod.rs` уже шлёт `"subagents": {}` и `"_meta": { "parameterizedModelPicker": true }`. Тест `the_negotiating_request_carries_both_versions` проверяет верхний `subagents`.
- Установленный Cursor CLI `2026.12.02`: схема `initialize` (`J.parse` в `dist-package/8096.index.js`) оставляет в `clientCapabilities` только `_meta`, `fs`, `terminal`. Обработчик в `7206.index.js` ставит `subagentsEnabled`, если `clientCapabilities.subagents` или `clientCapabilities._meta.subagents` равно `true` или объекту. Живые журналы сессий OpenIDEA: `ACP subagents capability negotiated: false`.
- При `false` Cursor показывает Task обычным инструментом (`kind: other`, заголовок `Task: …`) и вызывает расширение `cursor/task` через `extMethod`. `Client::on_request` в `crates/ide-agent/src/lib.rs` отвечает только на `session/request_permission` и `elicitation/create`; журнал Cursor: `ACP extension notification failed {"method":"cursor/task"}`.
- При `true` Cursor шлёт AIR-события, не стандартный ACP: `sessionUpdate: "subagent_spawned"` с `subagentSessionId`, `name`, `task`, `capabilities: {}`, `_meta.cursor.toolCallId`; затем `subagent_state_update` с `state` из `completed|failed|cancelled|disconnected`. В бандле есть `subagent_spawned` и нет `subagent_update`. Повторный запуск того же агента получает id `${agentId}.${runs}`. Объявление ставится в очередь ребёнка до его вывода; `onSessionRunStarted` создаёт presenter и вызывает `announce`.
- Даже при включённых субагентах presenter Cursor на `toolCallStarted` открывает карточку Task. При `session/load` replay сначала показывает завершённый Task (`replayToolCall`), затем `replaySubagentLifecycle`.
- OpenIDEA создаёт карточку только в `Conversation::apply` по `subagent_update` с `sessionId` ребёнка. `Timeline::apply` неизвестные виды отбрасывает. `Conversation::owner()` неизвестный id сессии считает родителем. `timeline::subagent_status` понимает `{state: running|requires_action|idle}` и `stopReason` `cancelled|error`.
- `Dialect::on_notification` нормализует обновления только при поколении 2. Для Cursor (v1) кадр уходит во внутренний обработчик без перевода.
- Карточки уже рисуют `SubagentCard` и `WorkingSubagents` по `type === "subagent"`. Нативные Claude и Codex сами шлют `subagent_update` и для Agent/Task не оставляют строку инструмента.
- Задача сохраняет `entries` и `subagents`. После перезапуска история берётся из файла; replay `session/load` отбрасывается, если история уже есть (`replaying` и не `adopts_replay`). У сохранённой задачи Cursor `Child Agent Timer` поля `subagents` нет.

## Goals / Non-Goals

**Goals:**

- Cursor включает субагентов на текущем CLI без правки CLI.
- AIR-события Cursor становятся `subagent_update`, дальше работает существующий путь карточек.
- Дочерние обновления не попадают в ленту родителя.
- Строка `Task: …` родителя скрывается, когда Cursor явно связал инструмент с субагентом.
- Карточки новых задач Cursor переживают перезапуск за счёт сохранения `entries` и `subagents`.

**Non-Goals:**

- Менять нативные драйверы Claude/Codex и вид карточек.
- Обрабатывать `cursor/task`.
- Давать Cursor кнопку остановки одного ребёнка.
- Переписывать задачи Cursor, сохранённые до фикса.

## Decisions

### 1. Объявить `_meta.subagents` рядом со стандартным `subagents`

Точный фрагмент `clientCapabilities`:

```json
{
  "subagents": {},
  "_meta": {
    "parameterizedModelPicker": true,
    "subagents": {}
  }
}
```

Верхний `subagents` остаётся для агентов, которые читают стандартное поле. `_meta.subagents: {}` проходит схему Cursor. Объект, не `true`: так же, как стандартное объявление OpenIDEA.

Альтернатива — только `_meta.subagents`. Отвергнута: сломает агентов, которые смотрят верхний ключ. Альтернатива — ждать правки CLI. Отвергнута постановкой.

Обновить `the_negotiating_request_carries_both_versions`: оба ключа — пустые объекты, `parameterizedModelPicker` на месте.

Когда субагенты включены, Cursor в `initialize` добавляет `sessionCapabilities.subagents: {}`. Отдельная ветка клиента для этого ответа не нужна.

### 2. Перевод AIR → `subagent_update` в `Dialect`, для v1 и v2

Место: `crates/ide-agent/src/acp/`, рядом с диалектом. Не в `Normalizer`: он вызывается только при поколении 2, а Cursor говорит на v1. Не в `Conversation`: туда уже приходит внутренний `subagent_update` от Claude/Codex; AIR-имена туда пускать незачем.

`Dialect::on_notification` для `session/update` сначала переводит Cursor-виды, затем для v2 по-прежнему нормализует. Нативный `subagent_update` проходит без изменений: перевод срабатывает только на `subagent_spawned` и `subagent_state_update`.

Таблица перевода (родительская сессия уведомления сохраняется):

| Вход Cursor                                                                      | Выход для ленты                                                                                                                                                                                        |
| -------------------------------------------------------------------------------- | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------ |
| `subagent_spawned`, `subagentSessionId`, `name`, `task`, `capabilities`, `_meta` | `subagent_update`: `sessionId` = `subagentSessionId`, `title` = `name`, `description` = `task`, `capabilities` как пришли, `state: { "state": "running" }`                                             |
| `subagent_state_update`, `state: "completed"`                                    | `subagent_update`: `sessionId` = `subagentSessionId`, `state: { "state": "idle", "stopReason": "end_turn" }`, без `title` и `description`                                                              |
| `state: "failed"`                                                                | `state: { "state": "idle", "stopReason": "error" }`                                                                                                                                                    |
| `state: "cancelled"`                                                             | `state: { "state": "idle", "stopReason": "cancelled" }`                                                                                                                                                |
| `state: "disconnected"`                                                          | как `cancelled`: обрыв связи с ребёнком — прерывание, а не его собственная ошибка; агента, прерванного перезапуском IDE, лента тоже показывает остановленным, а текста ошибки Cursor здесь не передаёт |
| `_meta.cursor.toolCallId`                                                        | сохранить на переведённом `subagent_update`, чтобы лента могла спрятать строку Task                                                                                                                    |
| (только для `subagent_spawned`)                                                  | добавить `_meta.openidea.announce: true`: кадр объявляет запуск, а не меняет состояние уже известной карточки (см. §3)                                                                                 |

Финал переводится без `title` и `description`. У `Timeline::subagent` patch-семантика: опущенное поле не меняется, `null` очищает. Поэтому имя и описание из spawn сохраняются без отдельной логики. Пометка `announce` лежит в пространстве `_meta.openidea`, которое OpenIDEA уже использует для своих ключей, и не пересекается с `_meta.cursor`.

`capabilities: {}` у Cursor не содержит `cancel`: карточка остаётся `cancellable: false`, кнопки остановки нет. Это совпадает с текущим правилом `Timeline::subagent`.

Стандартный `subagent_update` с `sessionId` ребёнка Cursor не шлёт; если когда-нибудь пришлёт, перевод его не трогает.

### 3. Регистрация ребёнка до его ленты; чужой id не считать родителем

`Conversation::apply` регистрирует ребёнка на `subagent_update`. Cursor ставит объявление ребёнка в очередь до его вывода (см. Context), поэтому к моменту первого кадра ребёнка карточка уже есть. На этом порядке держится правило ниже: кадры неизвестных сессий не копим, а отбрасываем.

Для Cursor определять адресата в начале `on_update_for_epoch`, до обработки настроек, usage и признаков начала хода родителя. Одного изменения `Conversation::owner` недостаточно. Этот метод также обслуживает permission и elicitation, их маршрутизацию не менять. Для остальных провайдеров сохранить текущую обработку.

Задачу Cursor код узнаёт так же, как уже делает в `cursor_retriable_error` и при отправке промпта: `self.shared.base_id(&provider) == "cursor"`, где `provider` — `task.provider` из состояния задачи. `base_id` сводит пользовательские экземпляры провайдера к встроенному id, поэтому настроенные копии Cursor тоже попадают под проверку. Новая маршрутизация включается только под этой проверкой. Перевод AIR в `Dialect` (§2) от провайдера не зависит: он срабатывает только на имена `subagent_spawned` и `subagent_state_update`, которые шлёт Cursor.

- Различать внешний `params.sessionId` (адресат) и внутренний `update.sessionId` (объявляемый ребёнок). Без внешнего id кадр идёт путём основной сессии.
- Адресат — известный ребёнок (`Conversation::owner` его находит): кадр идёт в ленту ребёнка, `SESSION_STATE` пропускается, как в текущем обработчике.
- Адресат — основная сессия: обычный путь родителя.
- Адресат есть, но это не основная сессия и не известный ребёнок: кадр отбрасывается и в ленту родителя не попадает. Ничего не копим и не применяем позже.
- id основной сессии ещё не известен (до ответа `session/new` или `session/fork`): кадр обрабатывается как кадр основной сессии, без задержки. Так ведёт себя текущий обработчик для любого id, которого нет среди детей.

Откуда брать id основной сессии. Отдельного поля, доступного из `on_update_for_epoch` во всех фазах, сейчас нет:

- После открытия — `Live::session` из `self.live`, если у этого `Live` открыт `peer`. Во время переподключения в слоте ещё может лежать прежний `Live` с закрытым `peer` и старым id; его не учитывать.
- Во время `session/load` — id из запроса. Сейчас он живёт только в локальной переменной `id` функции открытия сессии (ветка `session/load` в `crates/ide-agent/src/lib.rs`, рядом с `self.replaying.store(true, …)`). Нужно новое поле задачи, которое ставится перед запросом `session/load` и снимается после него, как `replaying`.
- `TaskState::session_id` для этого не годится: в нём id из файла задачи, и при `session/new` со `start_fresh` или при `session/fork` он остаётся старым до конца открытия. Кадры новой основной сессии тогда отбросились бы как чужие.

- Для AIR игнорировать пустой id ребёнка, ссылку на самого себя и неизвестное состояние. Финал (`subagent_state_update`) для ребёнка без карточки отбрасывается: карточку он не создаёт и в родителя не пишется. Переведённый финал приходит без пометки `announce`, а `Conversation::apply` сейчас создаёт карточку на любой `subagent_update` с новым id. Поэтому в задаче Cursor `subagent_update` без `_meta.openidea.announce` для неизвестного ребёнка отбрасывается. Нативного `subagent_update` Cursor не шлёт (§2), Claude и Codex под проверку не попадают.

Повторный spawn того же запуска не создаёт вторую карточку и не возвращает завершённому агенту статус работы. `Dialect` о карточках не знает, поэтому решение принимает лента. Сейчас `Timeline::subagent` на любой `subagent_update` с `state.running` ставит `Running` и сбрасывает `ended_ms`, то есть повторный переведённый spawn оживил бы завершённую карточку. Правило: если карточка с этим id уже есть, а кадр несёт `_meta.openidea.announce: true`, `Conversation::apply` и `Timeline::subagent` не меняют `status`, `error` и `ended_ms`, а `title` и `description` заполняют только если они пустые. Без существующей карточки такой кадр создаёт её обычным путём со статусом работы. Кадры без пометки (нативный `subagent_update` Claude/Codex, переведённый финал) обрабатываются без изменений. Финал приходит без `title` и `description`, и patch-семантика сохраняет имя и описание (§2).

Повторный запуск `${agentId}.${runs}` — новый `subagentSessionId`, новая карточка.

### 4. Спрятать строку Task родителя по `_meta.cursor.toolCallId`

Проверено по бандлу: Cursor не перестаёт слать `tool_call` / `tool_call_update` для Task, когда субагенты включены. Replay тоже сначала рисует Task. Claude прячет Agent/Task у себя в переводчике; для Cursor это делает клиент.

Использовать только непустой `_meta.cursor.toolCallId` из spawn в пределах текущей сессии и ленты конкретного родителя. Без связи создать карточку и сохранить инструмент. Совпадение заголовков ничего не доказывает.

Если инструмент уже показан, заменить его карточкой **по тому же индексу**. Убрать ключ из `tools`, зарегистрировать индекс в `cards`, передать его через `mark_dirty` и при `flush` отправить полный `AgentEvent::Entry`. Удаление из середины `entries` сдвинуло бы индексы плана, сообщений и других инструментов. Уже открытое окно получает изменения по индексу и при таком сдвиге могло бы показывать устаревшие записи.

Если spawn пришёл первым, добавить карточку обычным способом. В обоих порядках подавлять последующие `tool_call` и `tool_call_update` связанного запуска. Не подавлять одноимённые инструменты ребёнка и вызовы с тем же id в другой сессии. При изоляции или откате истории убрать связи с исключёнными карточками.

### 5. `cursor/task` не реализовывать

Spawn уже несёт имя, задачу и `toolCallId`. Карточка и сокрытие строки от `cursor/task` не зависят. OpenIDEA это расширение не обрабатывает: если оно придёт запросом, `Client::on_request` ответит `METHOD_NOT_FOUND`, если уведомлением — оно игнорируется. Каким путём его шлёт Cursor, мы не проверяли. Журнал Cursor может по-прежнему писать, что вызов расширения не удался; на ленту это не влияет.

### 6. Сохранение и replay

Новая задача Cursor после фикса пишет карточки в `entries` и переписку в `subagents`, как Claude/Codex. Тест `subagents_get_their_own_conversation` уже проверяет восстановление менеджера из того же каталога.

Перезапуск IDE: история читается из файла, replay `session/load` при непустой истории отбрасывается. При чтении файла `History::read` вызывает `Conversation::settle`. Завершённые карточки сохраняют итог, незавершённые получают `Cancelled` без фишки. Перезапуск не восстанавливает работающий процесс.

Пустая история с сохранённым id сессии (`adopts_replay`): replay Cursor при включённых субагентах пришлёт Task, spawn и state. Перевод и сокрытие строки должны работать и на этом пути.

Задачи, сохранённые до фикса, этим change не пересобираются.

### 7. Тесты

В `ide-agent`:

- initialize: верхний `subagents` и `_meta.subagents`.
- Dialect v1 и v2: `subagent_spawned` / `subagent_state_update` доходят до обработчика как `subagent_update` с нужным `sessionId` и `state`.
- Все четыре состояния Cursor, включая `disconnected`.
- Переведённый spawn несёт `_meta.openidea.announce: true`, финал — без `title` и `description`.
- Timeline/Conversation: spawn с пометкой для завершённой карточки не меняет статус и `ended_ms`, заполняет только пустые `title`/`description`; финал после spawn сохраняет имя и описание; нативный `subagent_update` с `state.running` без пометки переводит карточку в работу.
- Conversation: spawn регистрирует ребёнка; в задаче Cursor кадр неизвестного id до spawn отбрасывается и не пишется в родителя, после spawn кадр оказывается в ленте ребёнка; финал до spawn карточку не создаёт; до известного id основной сессии кадр идёт в родителя. В задаче другого провайдера кадр неизвестного id попадает в ленту родителя.
- Лента родителя: Task с тем же `toolCallId` исчезает после spawn и не возвращается на `tool_call_update`.
- Стандартный `subagent_update` Claude/Codex и фикстура `acp-v2/subagent.jsonl` без регрессии.
- Сохранение и повторное открытие менеджера с карточкой Cursor-формы.

Фронтенд не менять, пока живая проверка не покажет, что запись субагента не доходит до карточки.

### 8. Что показал apply

- Фронтенд не менялся: карточка, фишка и переписка ребёнка заработали от изменений в `ide-agent`.
- `cursor-agent acp` 2026.12.04 на `initialize` с `_meta.subagents: {}` отвечает `sessionCapabilities.subagents: {}`.
- Порядок событий (объявление ребёнка раньше его вывода) наблюдали на CLI 2026.12.02 и 2026.12.04.
- Живая проверка: задача Cursor с дочерним агентом на `sleep 120`. Пока он работал, в ленте была карточка, над полем ввода фишка, строки `Task: …` не было; переписка ребёнка открывалась, у родителя вывода ребёнка не было. После завершения осталась карточка, фишка пропала. После перезапуска IDE завершённая карточка и переписка на месте; прерванная показывает остановку без фишки.
- Claude Code и Codex проверили тем же сценарием: карточка есть, у Claude фишка над полем ввода тоже. У Codex фишку отдельным снимком не фиксировали: по тексту страницы она есть во время работы и пропадает после.
- Тёмную тему смотрели подменой `data-theme="dark"` на `<html>`, не через настройки.
- После мержа `upstream/main` в ветку живую проверку не повторяли; юнит-тесты `ide-agent` и clippy после мержа проходят.
- Запрос разрешения на команду ребёнка показывается в ленте родителя отдельной записью. Маршрутизацию permission этот change не меняет; её берёт отдельный change `cursor-acp-child-permission-routing`.

## Risks / Trade-offs

- [Cursor сменит схему `_meta` или имена AIR] → перевод проверен на CLI `2026.12.02` и `2026.12.04`; при обновлении CLI перепроверить журнал `ACP subagents capability negotiated` и виды `sessionUpdate`.
- [Cursor когда-нибудь пришлёт вывод ребёнка раньше объявления] → этот вывод пропадёт: в ленту родителя он не попадёт, в ленту ребёнка тоже. Сейчас объявление идёт первым (см. Context и §8: проверено на 2026.12.02 и 2026.12.04); при обновлении CLI перепроверить порядок.
- [Отбрасывание чужих id заденет другие агенты] → новая маршрутизация включается только при `base_id(&provider) == "cursor"` (§3).
- [Сокрытие Task по id спрячет не тот инструмент] → прятать только id из `_meta.cursor.toolCallId` объявленного субагента.
- [Пустые `capabilities` — нет кнопки Stop у ребёнка Cursor] → вне объёма; родительская остановка хода не меняется.
- [Старые задачи Cursor останутся со строкой Task] → так и оставляем, не восстанавливаем: переписки ребёнка в них нет, а связь строки с карточкой видна только по заголовку.

## Migration Plan

Выкат вместе с обычной сборкой приложения. Откат — предыдущая сборка: сохранённые `entries` и `subagents` читаются, новые запуски снова могут отображаться строкой Task. Отдельной миграции файлов нет.

## Open Questions

Нет.
