# Команды настроек MCP сканируют каталоги и читают секреты на главном потоке

Тип — производительность. Нашли при статическом ревью main; ничего не собирали, не запускали и не замеряли.

## Проблема

1. Страница Settings › Agents › MCP вызывает `agent_mcp_list`; правка сервера вызывает `agent_mcp_save`, `agent_mcp_save_json`, `agent_mcp_set_enabled`, `agent_mcp_remove` или `agent_mcp_import`. Все они объявлены как синхронные `pub fn` с `#[command(trust = always)]` (`crates/ide-host/src/ops/agent.rs:1517-1591`).
2. Для синхронной команды макрос адаптера в `src-tauri` генерирует обычный `#[tauri::command] pub fn` без `async` (`src-tauri/src/commands/mod.rs:94-107`). Tauri 2 по документации выполняет такие команды на главном потоке.
3. Каждый вызов начинается с `mcp_maps`. Тот вызывает `move_user_mcp_values` (обычно выходит сразу, если в настройках нет открытых значений) и `fill_mcp_values`, а `fill_mcp_values` дёргает `AgentSecrets::get` для каждого пустого значения env и заголовков (`agent.rs:1334-1342`, `1367-1388`).
4. `AgentSecrets::get` кэширует только найденные значения (`crates/ide-host/src/agent_secrets.rs:43-55`). Для ключа без сохранённого значения каждый вызов заново читает индексный файл хранилища и `agent-secrets.local.json`. В связку ОС он идёт только для ключей, которые есть в индексе (`crates/ide-ssh/src/secrets.rs:152-175`); на найденных значениях срабатывает кэш. Сам код предупреждает, что чтение из хранилища секретов может занимать десятки миллисекунд (`agent_secrets.rs:19-20`).
5. Затем `listed()` вызывает `discover_plugins`: обходит хранилища плагинов Copilot, Claude и Codex в `$HOME` и каждый корень воркспейса на два уровня вглубь (`monorepo_plugin_subdirs`, по пять проверок `is_dir` на папку), читает манифесты и канонизирует пути (`agent.rs:1454-1490`, `crates/ide-agent/src/plugins/mod.rs:135-155`, `4397-4418`).
6. Команды изменения ещё пишут настройки и вызывают `reload()` настроек всех открытых проектов (`persist_mcp_map`, `agent.rs:1390-1427`).
7. Здесь расходится: весь этот ввод-вывод идёт на UI-потоке. На большом монорепо (много папок на первых двух уровнях) или с несколькими MCP-серверами с секретами окно замирает, пока команда не вернётся. `agent_skills_list` делает тот же обход плагинов, но уже через `blocking()` (`agent.rs:1911-1921`), а MCP-команды — нет.

Где именно проблема: синхронные MCP-команды в `ops/agent.rs` выполняют файловый ввод-вывод и обход плагинов на главном потоке.

## Что меняем

- Делаем шесть команд `async` и выполняем тело через `blocking()`, как в `agent_skills_list`. Bindings перегенерируем (`pnpm gen:bindings`), если поменяется сигнатура.
- Кэшируем промахи в `AgentSecrets` (ключ без значения), сбрасываем их в `set` и `delete`.
- По желанию отдельным шагом: кэш `discover_plugins` по корню со сбросом по событиям файлового вотчера. Можно вынести в отдельный change.

## Не меняется

- Состав и формат списка MCP-серверов, правила одобрения workspace-серверов, место хранения секретов.
- Поведение команд для удалённой разработки (`openidea-server`), кроме того, что они перестанут блокировать поток вызова.

## Критерий проверки

- `pnpm perf` или ручной трейс: монорепо с большим числом папок на первых двух уровнях и три MCP-сервера с пустыми значениями env, которые берутся из хранилища. Замеряем блокировку главного потока при открытии Settings › MCP до и после. Не измеряли.
- Тест на `AgentSecrets`: второй `get` отсутствующего ключа не читает хранилище (фейковый store со счётчиком).
- Список серверов до и после совпадает.

## Открытые вопросы

- Насколько это заметно на реальных проектах, не измеряли. Порог «заметно» у нас — замер `pnpm perf`.
- Можно ли кэшировать промахи `AgentSecrets`, если секрет добавили вне IDE (другой процесс записал в связку)? Навскидку это редкий случай, а `set` и `delete` идут через этот же экземпляр.
- Утверждение про главный поток опирается на документацию Tauri 2 о синхронных командах; в работающем приложении не проверяли.

## Текст для GitHub issue

Title: MCP settings commands do file-system and credential-store I/O on the main thread

### Summary

`agent_mcp_list`, `agent_mcp_save`, `agent_mcp_save_json`, `agent_mcp_set_enabled`, `agent_mcp_remove` and `agent_mcp_import` are sync commands, so their derived Tauri adapters run on the main thread. Each call reads secrets for every empty env/header value and walks plugin stores and workspace roots. On large repos the Settings › MCP page can freeze the window. Found by static review; not measured.

### Mechanism

1. The commands are sync `pub fn` (`crates/ide-host/src/ops/agent.rs:1517-1591`); the adapter macro turns them into a non-async `#[tauri::command] fn` (`src-tauri/src/commands/mod.rs:94-107`), which Tauri 2 runs on the main thread.
2. `mcp_maps` → `fill_mcp_values` calls `AgentSecrets::get` for every empty value (`agent.rs:1334-1342`, `1378-1388`). `get` caches only hits (`crates/ide-host/src/agent_secrets.rs:43-55`), so a missing key re-reads the store index file and the local secrets file every time; keys listed in the index go to the OS credential store (`crates/ide-ssh/src/secrets.rs:152-175`).
3. `listed()` → `discover_plugins` walks the Copilot/Claude/Codex plugin stores under `$HOME` and each workspace root two levels deep with five `is_dir` checks per folder (`agent.rs:1454-1490`, `crates/ide-agent/src/plugins/mod.rs:135-155`, `4397-4418`).
4. Mutating commands also write settings and `reload()` every open project (`agent.rs:1390-1427`).
5. `agent_skills_list` does the same plugin discovery but through `blocking()` (`agent.rs:1911-1921`); the MCP commands don't.

### Expected vs actual

- Expected: opening or editing MCP settings never blocks the UI thread.
- Actual: all of the above runs on the UI thread.

### Proposed fix

- Make these commands `async` and run the body via `blocking()`, like `agent_skills_list`; regenerate bindings if needed.
- Cache misses in `AgentSecrets` and invalidate them in `set`/`delete`.
- Optionally cache `discover_plugins` per root with watcher-driven invalidation.

### How to verify

- `pnpm perf` or a manual trace on a repo with many folders in the first two levels and three MCP servers with stored env values: main-thread blocking when opening Settings › MCP, before and after. Not measured.
- `AgentSecrets` unit test: a second `get` of a missing key doesn't hit the store.
- The listed servers are unchanged.

## Решение

- Решение: берём с поправкой
- Приоритет: P0, сложность M
- Что поправить в proposal перед apply:
  - Перевести все шесть MCP-команд на `async` плюс `blocking`. Сериализовать изменение настроек вместе с чтением исходной карты, иначе будут потерянные параллельные обновления.
  - Проверить также уже асинхронные `agent_mcp_import_selected` и `agent_mcp_test`: они вызывают синхронные помощники.
  - Не кэшировать промахи бессрочно: в `agent_secrets.rs:49–53` отсутствие значения специально не кэшируется из-за временной недоступности хранилища. Кэш discovery делать отдельно.
- Порядок и зависимости: все шесть MCP-команд, включая `agent_mcp_save` и `agent_mcp_import`, остаются за этим change и убираются из `review-core-sync-commands-main-thread` (там дубль). Файлы: `ide-host/ops/agent.rs`, `crates/ide-host/tests/integration/{mcp,mcp_secrets}.rs`, при необходимости `src-tauri/tests/blocking_commands.rs` (общий тест с остальными core-изменениями). Подход к временным ошибкам хранилища секретов согласовать с `review-core-settings-get-keychain-main-thread`. Первая волна.
- Не проверено: реальная задержка команд, поведение на конкретных хранилищах секретов.
