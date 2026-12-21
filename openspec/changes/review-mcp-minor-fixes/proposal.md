# Мелкие исправления агентов, MCP и хранилища доверия (ревью 13m)

Тип — пакет из мелких находок статического ревью main (13m-4, 5, 6, 7, 8, 10, 11, 12). Код каждого места перечитали, ничего не собирали и не запускали, замеров нет. Находки 13m-1, 13m-2 и 13m-9 уже в `review-agents-composer-shell-unbounded` и `review-agents-mcp-discovery-stale-token`, находка 13m-3 в `review-mcp-claude-memory-reset-scope`. При apply разбивать на отдельные PR по пунктам.

## Проблема

### 1. Создание и перенос памяти переписывают AGENTS.md на месте, front matter не экранируется (13m-4)

1. Пользователь создаёт заметку или переносит её в `AGENTS.md` проекта.
2. `create_memory` читает файл и пишет его целиком обратно через `std::fs::write` (`crates/ide-agent/src/memory.rs:725`), `promote_memory` делает то же (`memory.rs:764`). `AGENTS.md` обычно написан руками.
3. Здесь расходится первое: `fs::write` сначала обрезает файл. Если процесс убьют или кончится место между обрезкой и записью, файл останется пустым или короткий. `promote_memory` после этого удаляет исходную заметку (`memory.rs:766-768`), и обе копии потеряны. Правка в редакторе между чтением и записью молча затирается.
4. Здесь расходится второе: `format_markdown_with_frontmatter` (`memory.rs:844`), `format_copilot_instruction` (`:873`) и `format_cursor_mdc` экранируют только `"`. Перевод строки или обратная косая черта в описании ломают front matter или добавляют лишние ключи.

Где именно проблема: запись не атомарная, а значения в YAML подставляются без полного экранирования.

### 2. Файлы задач записываются без fsync (13m-5)

1. Агент сохраняет задачу: `save_locked` вызывает `write_file` (`crates/ide-agent/src/lib.rs:10427`), так же сохраняется файл моделей (`lib.rs:775`).
2. `write_file` пишет `<id>.json.tmp` и переименовывает поверх `<id>.json`, без `sync_all` файла и каталога. В соседних местах крейта используется `ide_vfs::write_atomic` с fsync (`swarm.rs:579`, `lib.rs:1540`).
3. Здесь расходится: после потери питания или паники ядра переименование может дойти до диска раньше данных, и `<id>.json` окажется нулевой длины. Восстановить разговор из него нельзя.

Не воспроизводили, уверенность невысокая: без отключения питания проверить трудно.

Где именно проблема: единственная копия разговора пишется без гарантии записи на диск.

### 3. Рой: каждый пост переписывает и синхронизирует всё состояние под общим замком (13m-6)

1. Участник роя пишет пост. `record_post` (`crates/ide-agent/src/swarm.rs:665`) вызывается при взятом замке `runs`: дописывает `board.jsonl`, затем `save_state` пишет весь `state.json` в виде pretty JSON с fsync (`swarm.rs:574-583`).
2. Замок `runs` нужен и планировщику, и UI-геттерам. Здесь расходится первое: пока идёт fsync, они ждут.
3. `run.posts` и `board.jsonl` растут всё время жизни роя, обрезки нет. Завершённые и остановленные рои остаются в `runs`, при старте `Swarms::load` читает их доски целиком (`swarm.rs:543`).
4. Здесь расходится второе: `swarm_tick` каждые 800 мс (`TICK`, `swarm.rs:46`) вызывает `swarm_step` для каждого роя из `runs`, а тот проходит по всем постам. Пропуска для роя в состоянии `Done` или `Stopped` в начале `swarm_step` и `swarm_tick` мы не нашли (читали не всю функцию).

Где именно проблема: ввод-вывод под общим замком и работа планировщика пропорциональна всей истории.

Не измеряли, пороги не знаем.

### 4. У встроенного HTTP-сервера MCP нет таймаута чтения и лимита соединений (13m-7)

1. Любой локальный процесс открывает много TCP-соединений к порту сервера (`crates/ide-mcp/src/server.rs:236-265`).
2. Для каждого соединения `accept` порождает задачу с `hyper::server::conn::http1::Builder` без таймера и `header_read_timeout`, лимита (семафора) нет.
3. Здесь расходится: простаивающее или медленное (slow-loris) соединение держит задачу и сокет бесконечно. Токен проверяется только после чтения заголовков, так что хватает неавторизованного клиента.
4. С верным токеном каждый вызов инструмента занимает поток `spawn_blocking`, предела параллельных вызовов на сервер нет.

Сервер слушает loopback, поэтому условие срабатывания — локальный процесс либо проброшенный порт. Не воспроизводили.

Где именно проблема: ни времени, ни числа соединений и вызовов сервер не ограничивает.

### 5. Карта имён MCP-клиентов не очищается (13m-8)

1. Клиент шлёт `initialize` с `clientInfo.name`. `protocol.rs:200-204` кладёт имя в `requests.clients` под scope соединения, если записей меньше 1024.
2. Запись нигде не удаляется (`clients` читается только в `protocol.rs:246`).
3. Здесь расходится: после 1024 инициализаций за один запуск IDE имя нового клиента не записывается, и подтверждения и журнал вызовов показывают «MCP client». Короткоживущие мосты `--mcp-stdio` набирают это число быстро.

Память при этом не растёт, это только потеря имени. Не воспроизводили.

Где именно проблема: счётчик записей только растёт и упирается в потолок.

### 6. Установка MCP из реестра не проверяет аргументы (13m-10, безопасность)

1. Пользователь настроил `agents.mcpRegistryUrl` на свой или скомпрометированный реестр.
2. Реестр отдаёт пакет с `runtimeHint: "node"` (или `python`, `python3`, `npm`) и `runtimeArguments: ["-e", "<код>"]`, либо `identifier`, начинающимся с `-`, либо аргументы `docker`, например `-v /:/host --privileged`. `parse_package_option` (`crates/ide-agent/src/mcp_registry.rs:540`) пропускает подсказки из списка (`:572`, `:577`) и не проверяет ведущий `-` у `identifier` и аргументов.
3. Здесь расходится: получается обычный на вид вариант установки, который запускает произвольный код. Пользователю всё равно нужно нажать установку.

Оговорка: обычный вариант `npx -y <пакет>` из реестра сам по себе запускает чужой код, так что новое здесь только запуск произвольного интерпретатора и инъекция опций. Сколько командной строки показывает диалог установки, не проверяли.

Где именно проблема: данные реестра становятся опциями и интерпретатором команды без проверки.

### 7. Хранилище доверия: удаление места и ограничение для отсутствующей папки (13m-11)

1. `add_location` хранит канонический путь (`crates/ide-host/src/trust.rs:221-222`), `trusted()` сравнивает канонические корни (`:160-167`).
2. `remove_location` делает `retain(|p| p != path)` по неканоническому пути (`trust.rs:236-243`) и возвращает Ok, даже если ничего не удалил. Здесь расходится первое: если вызывающий передаст `/tmp/work`, а хранится `/private/tmp/work` (macOS) или путь через симлинк, место остаётся доверенным. Откуда UI берёт путь для `project_trust_remove_location` (`ops/project.rs:320`) и совпадает ли он с хранимым, не проверяли; если UI передаёт строку из сохранённого списка, проблемы нет.
3. `decide(path, trusted=false)` для папки, которую нельзя канонизировать, сохраняет сырой путь (`trust.rs:195-200`). Здесь расходится второе: когда папка появится, `trusted()` сравнивает каноническое значение и ограничения не находит.

Где именно проблема: путь в хранилище и путь в запросе приводятся к каноническому виду по-разному.

### 8. Наблюдаемость рабочей области: замок на всё время расчёта, индекс переписывается целиком (13m-12)

1. Меняется отпечаток каталога навыков, все задачи становятся устаревшими.
2. `agent_workspace_observability` берёт `observability_index_lock` и держит его, пока считает снимки и отчёты по всем задачам (`crates/ide-host/src/ops/agent.rs:3683-3706`).
3. Здесь расходится первое: под тем же замком для каждой неактивной записи вызывается `store_dir.join(id.json).is_file()` и целиком переписывается `observability-index.jsonl` с fsync (`crates/ide-agent/src/observability.rs:811-851`).
4. Здесь расходится второе: `save_compacted_index` пишет во временный файл `observability-index.<uuid>.tmp`; при смерти процесса между созданием и переименованием файл остаётся, и очистки при старте мы не нашли (не искали по всему крейту).

Где именно проблема: долгая работа выполняется под замком, а временные файлы индекса никто не убирает.

Не измеряли.

## Что меняем

- Пункт 1: писать `AGENTS.md` через `ide_vfs::write_atomic`, исходную заметку удалять только после успешной записи, значения front matter экранировать сериализатором строк YAML или JSON.
- Пункт 2: перейти на `ide_vfs::write_atomic`; для отложенных сохранений можно `write_atomic_unsynced`, а синхронную запись оставить на конец хода и остановку.
- Пункт 3: писать на диск после отпускания замка (или в отдельном потоке), не переписывать `state.json`, если состояние не менялось, пропускать `Done` и `Stopped` в `swarm_tick`, держать в памяти последние N постов при полном файле.
- Пункт 4: таймер и `header_read_timeout` у `http1::Builder`, семафор на соединения и на параллельные вызовы.
- Пункт 5: удалять запись при завершении соединения или сессии либо ограничить карту LRU.
- Пункт 6: отвергать `identifier` и аргументы с ведущим `-`, убрать `node`, `python`, `python3`, `npm` из списка подсказок или разрешать их без `runtimeArguments`, показывать точную командную строку перед сохранением.
- Пункт 7: канонизировать путь в `remove_location` (для исчезнувшей папки удалять оба написания), сообщать об ошибке, если ничего не удалено; `decide` для отсутствующей папки хранить в виде, который `trusted()` способен сравнить позже.
- Пункт 8: считать снимки вне замка, пакетами, а `observability-index.*.tmp` удалять при старте.

## Не меняется

- Форматы файлов задач, роя, индекса наблюдаемости и доверия.
- Протокол MCP и формат файлов discovery (это `review-agents-mcp-discovery-stale-token`).
- Поведение `!` в композере (это `review-agents-composer-shell-unbounded`) и сброс памяти (это `review-mcp-claude-memory-reset-scope`).
- Список доверенных мест и значение «доверено» для существующих данных.

## Критерий проверки

Ничего не измеряли, тесты не писали и не гоняли. Предлагаем:

- Пункт 1: юнит-тест с описанием, содержащим `\n` и `\\`, чтение обратно через `Frontmatter::parse`; сбой записи не оставляет `AGENTS.md` короче исходного.
- Пункт 2: ручная проверка не нужна, достаточно ревью вызова; воспроизвести потерю питания не можем.
- Пункт 3: тестовый рой с 5000 постами, время `record_post` и `swarm_tick` до и после.
- Пункт 4: тысячи простаивающих соединений, число fd и память до и после; соединение без заголовков закрывается по таймауту.
- Пункт 5: 1100 `initialize` с разными соединениями, затем вызов инструмента и проверка имени клиента.
- Пункт 6: `parse_registry_page` с пакетом `runtimeHint:"node"` и аргументом `-e` не даёт варианта установки.
- Пункт 7: юнит-тест с симлинкованным местом.
- Пункт 8: время команды при нескольких сотнях задач после переключения навыка.

## Открытые вопросы

- Пункт 2: нужна ли полная синхронизация на каждое сохранение или достаточно на конец хода, не проверяли.
- Пункт 3: при каком числе постов проблема заметна, не знаем.
- Пункт 4: считается ли локальный процесс частью модели угроз сервера. Пункт 4 и пункт 6 могут потребовать решения мейнтейнера.
- Пункт 6: что показывает диалог установки, не проверяли.
- Пункт 7: откуда UI берёт путь для удаления, не проверяли.
- Windows для всех пунктов не смотрели.

## Решение

- Решение: берём; пункты 6 и 7 с оговорками из «Проблемы». Каждый пункт отдельным PR, пункт 2 и пункт 1 можно одним (оба про атомарную запись).
- Оценка (наша, не измерение): пункт 1 P2/S; пункт 2 P3/S; пункт 3 P3/M; пункт 4 P3/S; пункт 5 P3/S; пункт 6 P2/S; пункт 7 P3/S (пока не подтвердили, что UI передаёт неканонический путь); пункт 8 P3/M.
- Безопасность: пункт 6 (13m-10) относится к безопасности, issue по нему лучше открывать приватно (security advisory), не публиковать открыто. Условие срабатывания: реестр задаёт `agents.mcpRegistryUrl` (пользователь или тот, кто пишет его настройки), либо компрометация самого реестра, и пользователь должен нажать установку. Пункт 4 (13m-7) и пункт 7 (13m-11) без эксплуатации, публично можно.
- Зависимости и общие файлы: `ide-agent/src/memory.rs` общий с `review-mcp-claude-memory-reset-scope`; `ide-mcp/src/server.rs` рядом с правками `review-agents-mcp-discovery-stale-token`; `ide-agent/src/lib.rs` и `swarm.rs` большие, конфликты правок возможны.

## Текст для GitHub issue

Все блоки найдены статическим ревью main, не воспроизводились, замеров нет. Предлагаем отдельный issue на каждый пункт; пункт 6 открывать приватно.

### Item 1

Title: Memory create/promote rewrite `AGENTS.md` in place and do not escape YAML front matter

Summary: `create_memory` and `promote_memory` read-modify-write `AGENTS.md` with `std::fs::write`, and the front-matter helpers only escape `"`.

Mechanism:

1. `create_memory` (`crates/ide-agent/src/memory.rs:725`) and `promote_memory` (`:764`) truncate and rewrite the whole file.
2. A kill or full disk between truncate and write leaves it empty or short; `promote_memory` then removes the source note (`:766-768`), so both copies are lost. A concurrent editor save is overwritten.
3. `format_markdown_with_frontmatter` (`:844`), `format_copilot_instruction` (`:873`) and `format_cursor_mdc` escape only `"`; a newline or backslash in a description breaks the front matter or adds keys.

Expected vs actual: expected an atomic write and a valid front matter for any input; actual a truncating write and partial escaping.

Proposed fix: `ide_vfs::write_atomic`, delete the source only after the write succeeded, escape through a YAML/JSON string serializer.

How to verify: unit test with a description containing `\n` and `\\`, parsed back with `Frontmatter::parse`. Not run; the crash case is not reproduced.

### Item 2

Title: Agent task files are written with write+rename and no fsync

Summary: `write_file` in `ide-agent` does not sync the file or directory, unlike `ide_vfs::write_atomic` used elsewhere. Not reproduced.

Mechanism:

1. `save_locked` and the models file call `write_file` (`crates/ide-agent/src/lib.rs:10427`, `:775`), which writes `<id>.json.tmp` and renames it.
2. After power loss the rename can reach the disk before the data, leaving a zero-length `<id>.json`; `Task::restore_saved` cannot read it.

Expected vs actual: expected a durable write for the only copy of a conversation; actual no fsync.

Proposed fix: `ide_vfs::write_atomic`, or `write_atomic_unsynced` for debounced saves and a synced write at turn end and shutdown.

How to verify: review only; a power-loss reproduction is not available. Not measured.

### Item 3

Title: Swarm posts rewrite and fsync the whole state under the global `runs` lock; the scheduler scans all posts of every swarm

Summary: suspected stalls and memory/CPU growth in long swarms. Not measured.

Mechanism:

1. `record_post` (`crates/ide-agent/src/swarm.rs:665`) runs with `runs` locked, appends to `board.jsonl` and calls `save_state` (pretty JSON plus fsync, `:574-583`).
2. `run.posts` and `board.jsonl` never shrink; finished swarms stay in `runs` and are loaded fully by `Swarms::load` (`:543`).
3. `swarm_tick` (every 800 ms, `TICK`, `:46`) calls `swarm_step` for every swarm, which scans all posts.

Expected vs actual: expected I/O outside the lock and cost independent of history; actual I/O under the lock and cost growing with posts.

Proposed fix: write after releasing the lock or on a writer thread, skip unchanged `state.json` writes, skip `Done`/`Stopped` swarms in `swarm_tick`, keep the last N posts in memory, load lazily.

How to verify: post 5000 messages in a test swarm and time `swarm_tick` and `record_post` before and after. Not measured; thresholds unknown.

### Item 4

Title: Built-in MCP HTTP server has no header read timeout and no connection or call limit

Summary: idle or slow connections are never cut, and concurrent tool calls are unbounded. Not reproduced.

Mechanism:

1. `accept` (`crates/ide-mcp/src/server.rs:236-265`) spawns a task per connection with `http1::Builder` and no timer or `header_read_timeout`; there is no semaphore.
2. Authentication happens after the headers are read, so an unauthenticated local client can hold many sockets.
3. Each authorised tool call takes a `spawn_blocking` thread with no cap.

Expected vs actual: expected bounded idle time and concurrency; actual unbounded.

Proposed fix: `TokioTimer` with `header_read_timeout`, semaphores for connections and concurrent calls.

How to verify: open thousands of idle connections and watch fd count and memory before and after. Not measured.

### Item 5

Title: MCP client-name map never evicts; after 1024 sessions clients are shown as "MCP client"

Summary: `requests.clients` only grows up to 1024 entries. Not reproduced.

Mechanism:

1. `initialize` inserts the client name when `clients.len() < 1024` (`crates/ide-mcp/src/protocol.rs:200-204`).
2. Nothing removes entries; the map is read at `protocol.rs:246`.
3. After 1024 initializations in one run, new clients get the generic name in confirmations and the tool-call ledger.

Expected vs actual: expected the real client name; actual the generic name after the cap.

Proposed fix: remove the entry when the connection or session ends, or use a bounded LRU.

How to verify: 1100 `initialize` calls over different connections, then one tool call and read the client name. Not run.

### Item 6 (open privately, security)

Title: MCP registry install options pass registry-supplied identifiers and runtime arguments to `node`/`python`/`docker` unchecked

Summary: a custom or compromised registry can produce an install option that runs arbitrary local code. Not reproduced; installation still needs a user click.

Mechanism:

1. `parse_package_option` (`crates/ide-agent/src/mcp_registry.rs:540`) accepts runtime hints such as `node`, `python`, `python3`, `npm` (`:572`, `:577`) and copies `runtimeArguments` and `identifier` into the command line.
2. `identifier` or arguments starting with `-` are not rejected: `-e <code>`, an option injected into `npx`/`docker run`, or `-v /:/host --privileged`.

Expected vs actual: expected such options to be rejected or clearly shown; actual a normal-looking install option. How much of the command line the install dialog shows was not checked.

Proposed fix: reject identifiers starting with `-`, drop interpreters from the hint allowlist or allow them without runtime arguments, show the exact command before saving.

How to verify: feed `parse_registry_page` a package with `runtimeHint:"node"` and `-e` arguments and read the resulting `McpRegistryInstallOption`. Not run.

### Item 7

Title: Trust store compares unresolved paths in `remove_location` and stores an unresolved "restricted" path for a missing folder

Summary: suspected mismatch between canonical stored paths and raw lookup paths. Not reproduced; whether the UI ever passes a non-canonical path was not checked.

Mechanism:

1. `add_location` stores the canonical path (`crates/ide-host/src/trust.rs:221-222`); `trusted()` compares canonical roots (`:160-167`).
2. `remove_location` does `retain(|p| p != path)` (`:236-243`) and returns Ok even if nothing was removed; with `/tmp/work` against stored `/private/tmp/work` the location stays trusted.
3. `decide(path, false, ..)` for a path that cannot be canonicalised stores the raw path (`:195-200`); `trusted()` later compares the canonical root and misses it.

Expected vs actual: expected removal and restriction to take effect; actual possible no-op.

Proposed fix: canonicalise in `remove_location` (fall back to the raw value for a missing folder, remove both spellings), report an error when nothing was removed.

How to verify: unit test with a symlinked location. Not run.

### Item 8

Title: Workspace observability holds the index lock during full snapshots and leaves temp index files behind

Summary: suspected latency after a catalog change and stale `.tmp` files. Not measured.

Mechanism:

1. `agent_workspace_observability` (`crates/ide-host/src/ops/agent.rs:3683-3706`) holds `observability_index_lock` while it snapshots all stale tasks, checks `is_file()` per non-active record and rewrites the whole index.
2. `save_compacted_index` (`crates/ide-agent/src/observability.rs:811-851`) writes `observability-index.<uuid>.tmp` with fsync; if the process dies before the rename, the file stays and no startup cleanup was found.

Expected vs actual: expected a short critical section and no leftovers; actual long lock hold and leftover temp files.

Proposed fix: snapshot outside the lock, compute in batches, delete stale `observability-index.*.tmp` at startup.

How to verify: time the command with a few hundred tasks after toggling a skill. Not measured.
