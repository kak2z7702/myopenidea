# Мелкие исправления памяти агентов, файлов задач и имён MCP-клиентов (ревью 13m)

Тип — пакет из мелких находок статического ревью main (остались 13m-4, 13m-5 и 13m-8, номера пунктов прежние). Код каждого места перечитали, ничего не собирали и не запускали, замеров нет. Находки 13m-1, 13m-2 и 13m-9 уже в `review-agents-composer-shell-unbounded` и отдельный change, находка 13m-3 в `review-mcp-claude-memory-reset-scope`. При apply разбивать на отдельные PR по пунктам.

## Проблема

### 1. Создание и перенос памяти переписывают AGENTS.md на месте, front matter не экранируется (13m-4)

1. Пользователь создаёт заметку или переносит её в `AGENTS.md` проекта.
2. `create_memory` читает файл и пишет его целиком обратно через `std::fs::write` (`crates/ide-agent/src/memory.rs:725`), `promote_memory` делает то же (`memory.rs:764`). `AGENTS.md` обычно написан руками.
3. Здесь расходится первое: `fs::write` сначала обрезает файл. Если процесс убьют или кончится место между обрезкой и записью, файл останется пустым или короткий. Исходную заметку `promote_memory` удаляет только после успешной записи (`memory.rs:764-768`), так что потерять обе копии можно лишь при отключении питания. Правка в редакторе между чтением и записью молча затирается.
4. Здесь расходится второе: `format_markdown_with_frontmatter` (`memory.rs:844`), `format_copilot_instruction` (`:873`) и `format_cursor_mdc` экранируют только `"`. Обратная косая черта (путь Windows, регулярное выражение, glob) уходит в YAML в двойных кавычках как есть, и внешний агент прочтёт её как escape-последовательность. Наш же `frontmatter::unquote` (`crates/ide-agent/src/frontmatter.rs:3`) экранирование не снимает, поэтому чинить надо обе стороны, иначе в UI появятся `\\`.

Где именно проблема: запись не атомарная, а значения в YAML подставляются без полного экранирования.

### 2. Файлы задач записываются без fsync (13m-5)

1. Агент сохраняет задачу: `save_locked` вызывает `write_file` (`crates/ide-agent/src/lib.rs:7968`), так же сохраняется файл моделей (`lib.rs:1042`).
2. `write_file` пишет `<id>.json.tmp` и переименовывает поверх `<id>.json`, без `sync_all` файла и каталога. В соседних местах крейта используется `ide_vfs::write_atomic` с fsync (`swarm.rs:586`, `lib.rs:2028`).
3. Здесь расходится: после потери питания или паники ядра переименование может дойти до диска раньше данных, и `<id>.json` окажется нулевой длины. Восстановить разговор из него нельзя.

Не воспроизводили, уверенность невысокая: без отключения питания проверить трудно.

Где именно проблема: единственная копия разговора пишется без гарантии записи на диск.

### 5. Карта имён MCP-клиентов не очищается (13m-8)

1. Клиент шлёт `initialize` с `clientInfo.name`. `protocol.rs:213-215` кладёт имя в `requests.clients` под scope соединения, если записей меньше 1024.
2. Запись нигде не удаляется (`clients` читается только в `protocol.rs:269`).
3. Здесь расходится: после 1024 инициализаций за один запуск IDE имя нового клиента не записывается, и подтверждения и журнал вызовов показывают «MCP client». Короткоживущие мосты `--mcp-stdio` набирают это число быстро.

Память при этом не растёт, это только потеря имени. Не воспроизводили.

Где именно проблема: счётчик записей только растёт и упирается в потолок.

## Что меняем

- Пункт 1: писать `AGENTS.md` через `ide_vfs::write_atomic`, значения front matter экранировать сериализатором строк YAML или JSON.
- Пункт 2: перейти на `ide_vfs::write_atomic`; для отложенных сохранений можно `write_atomic_unsynced`, а синхронную запись оставить на конец хода и остановку.
- Пункт 5: удалять запись при завершении соединения или сессии либо ограничить карту LRU.

## Не меняется

- Формат файлов задач.
- Протокол MCP и формат файлов discovery (это отдельный change).
- Поведение `!` в композере (это `review-agents-composer-shell-unbounded`) и сброс памяти (это `review-mcp-claude-memory-reset-scope`).

## Критерий проверки

Ничего не измеряли, тесты не писали и не гоняли. Предлагаем:

- Пункт 1: юнит-тест с описанием, содержащим `\n` и `\\`, чтение обратно через `Frontmatter::parse`; сбой записи не оставляет `AGENTS.md` короче исходного.
- Пункт 2: ручная проверка не нужна, достаточно ревью вызова; воспроизвести потерю питания не можем.
- Пункт 5: 1100 `initialize` с разными соединениями, затем вызов инструмента и проверка имени клиента.

## Открытые вопросы

- Пункт 2: нужна ли полная синхронизация на каждое сохранение или достаточно на конец хода, не проверяли.
- Windows для всех пунктов не смотрели.

## Решение

- Решение: берём. Каждый пункт отдельным PR, пункт 2 и пункт 1 можно одним (оба про атомарную запись).
- Оценка (наша, не измерение): пункт 1 P3/S; пункт 2 P3/S; пункт 5 P3/S.
- Зависимости и общие файлы: `ide-agent/src/memory.rs` общий с `review-mcp-claude-memory-reset-scope`; `ide-mcp/src/protocol.rs` рядом с правками отдельный change; `ide-agent/src/lib.rs` сейчас правят открытые PR #12267 и #12316 и соседняя сессия (codex-rollback).

## Снято при сверке 2026-12-22

- Пункт 3 (рой): не стоит делать. Остановленный рой теперь выходит до просмотра постов (`crates/ide-agent/src/swarm.rs:904`), посты приходят раз в ход агента, а проход по тысячам записей в памяти раз в 800 мс дёшев. Не замеряли.
- Пункт 4 (таймауты сервера MCP): не стоит делать. По умолчанию сервер слушает 127.0.0.1, а локальный процесс того же пользователя навредит и без него. Таймаута и лимита в коде по-прежнему нет (`crates/ide-mcp/src/server.rs:229-262`); если кто-то откроет сервер наружу настройкой адреса, к пункту можно вернуться.
- Пункт 6 (реестр MCP): не стоит делать. Реестр, которому пользователь доверился, и так задаёт пакет для `npx -y`, то есть любой код; запрет `node -e` ничего не закрывает. Диалог настройки показывает полную команду (`src/features/agents/McpRegistryBrowse.tsx`, «Preview»), быстрая установка — нет.
- Пункт 7 (хранилище доверия): ошибочно. UI передаёт в `project.removeTrustedLocation` путь из сохранённого списка (`src/features/project-trust/index.tsx:225`), он совпадает с хранимым. Отзыв доверия для исчезнувшей папки берёт путь оттуда же, то есть уже канонический.
- Пункт 8 (наблюдаемость): не стоит делать. Замок держат намеренно, об этом говорит комментарий в `crates/ide-host/src/ops/agent.rs:3977`, работа идёт на blocking-пуле, замок нужен только этому отчёту. Забытый `.tmp` после падения — один небольшой файл.

## Текст для GitHub issue

Все блоки найдены статическим ревью main, не воспроизводились, замеров нет. Предлагаем отдельный issue на каждый пункт.

### Item 1

Title: Memory create/promote rewrite `AGENTS.md` in place and do not escape YAML front matter

Summary: `create_memory` and `promote_memory` read-modify-write `AGENTS.md` with `std::fs::write`, and the front-matter helpers only escape `"`.

Mechanism:

1. `create_memory` (`crates/ide-agent/src/memory.rs:725`) and `promote_memory` (`:764`) truncate and rewrite the whole file.
2. A kill or full disk between truncate and write leaves it empty or short (the source note is removed only after a successful write, `:764-768`). A concurrent editor save is overwritten.
3. `format_markdown_with_frontmatter` (`:844`), `format_copilot_instruction` (`:873`) and `format_cursor_mdc` escape only `"`; a backslash in a description or glob is read as an escape by the agent that parses the YAML.

Expected vs actual: expected an atomic write and a valid front matter for any input; actual a truncating write and partial escaping.

Proposed fix: `ide_vfs::write_atomic`, escape through a YAML/JSON string serializer, and unescape in the shared `unquote`.

How to verify: unit test with a description containing `\n` and `\\`, parsed back with `Frontmatter::parse`. Not run; the crash case is not reproduced.

### Item 2

Title: Agent task files are written with write+rename and no fsync

Summary: `write_file` in `ide-agent` does not sync the file or directory, unlike `ide_vfs::write_atomic` used elsewhere. Not reproduced.

Mechanism:

1. `save_locked` and the models file call `write_file` (`crates/ide-agent/src/lib.rs:7968`, `:1042`), which writes `<id>.json.tmp` and renames it.
2. After power loss the rename can reach the disk before the data, leaving a zero-length `<id>.json`; `Task::restore_saved` cannot read it.

Expected vs actual: expected a durable write for the only copy of a conversation; actual no fsync.

Proposed fix: `ide_vfs::write_atomic`, or `write_atomic_unsynced` for debounced saves and a synced write at turn end and shutdown.

How to verify: review only; a power-loss reproduction is not available. Not measured.

### Item 5

Title: MCP client-name map never evicts; after 1024 sessions clients are shown as "MCP client"

Summary: `requests.clients` only grows up to 1024 entries. Not reproduced.

Mechanism:

1. `initialize` inserts the client name when `clients.len() < 1024` (`crates/ide-mcp/src/protocol.rs:213-215`).
2. Nothing removes entries; the map is read at `protocol.rs:269`.
3. After 1024 initializations in one run, new clients get the generic name in confirmations and the tool-call ledger.

Expected vs actual: expected the real client name; actual the generic name after the cap.

Proposed fix: remove the entry when the connection or session ends, or use a bounded LRU.

How to verify: 1100 `initialize` calls over different connections, then one tool call and read the client name. Not run.

## Итог

Дата: 2026-12-24. Код читали на upstream/main 0fa5739f7, ничего не собирали и не запускали.

Вердикт: пункты 1 и 2 вынесены в `review-mcp-agents-md-in-place-write` и `review-agents-task-file-fsync`, пункт 5 не делаем. При сверке нашли ещё `review-mcp-create-rule-overwrites`.

Причина: у пункта 5 страдает только подпись клиента.

Что осталось реальным, но не стоит PR:

- Пункт 1, экранирование: обратная косая черта в описании правила попадает в YAML как есть.
- Пункт 5: после 1024 подключений за запуск новые клиенты названы «MCP client».
