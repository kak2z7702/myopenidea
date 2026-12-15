# Не отправлять токен MCP по адресу из устаревшей записи discovery

Тип — безопасность. Находка статического ревью (07-11); код main перечитали, ничего не собирали и не запускали, эксплуатацию не воспроизводили.

## Проблема

Файлы discovery хранят адрес, порт и токен сервера MCP. stdio-мост читает их и шлёт запросы с этим токеном. Если IDE упала, запись остаётся, и по её адресу может ответить кто угодно.

1. IDE с включённым MCP-сервером пишет `<app-data>/mcp/server.json` и копию `servers/<pid>-<port>.json` (`crates/ide-mcp/src/discovery.rs:67-72`). В файле лежит `token`.
2. IDE падает (kill, паника, потеря питания). Записи никто не удаляет: `remove_server` вызывается только при штатной остановке сервера (`crates/ide-mcp/src/server.rs:218`).
3. Другой процесс на этой машине занимает тот же порт. Порт выше 1024 может занять любой локальный процесс любого пользователя, права на файл discovery для этого не нужны.
4. Агент запускает `openidea --mcp-stdio`. Мост берёт `Discovery::candidates` (`stdio.rs:209`). Функция отдаёт основную запись `server.json` и все записи из `servers/` без проверки живости (`discovery.rs:123-134`).
5. Для каждого кандидата мост открывает TCP-соединение на `info.address:info.port` и шлёт POST с заголовком `Authorization: Bearer <token из записи>` (`stdio.rs:391-406`). Тело запроса — сообщения MCP агента: путь проекта в строке запроса, аргументы инструментов, содержимое результатов. Если кандидатов несколько, `serves_project` опрашивает каждого (`stdio.rs:330-342`), то есть чужой процесс получает токен даже когда рядом есть живая IDE.
6. Здесь расходится: мост не проверяет, что на порту отвечает именно OpenIDEA, а запись, которую нужно удалить, сама «оживает», когда порт занят.

Что утекает:

- Всегда: тело запросов агента (путь проекта, аргументы вызовов инструментов) уходит процессу, который не IDE.
- Токен, если включён «фиксированный токен» (`fixed_token`, по умолчанию выключен, `crates/ide-core/src/settings.rs:807`). Тогда токен лежит в `mcp/token` и следующий запуск IDE берёт его же (`discovery.rs:29-39`, `crates/ide-host/src/mcp/service.rs:121-129`). Утёкший токен остаётся действующим для новой IDE.
- Без фиксированного токена токен мёртв после перезапуска IDE: вред — запросы не по адресу и их содержимое.

Устаревшая запись переживает и перезапуск IDE:

- `Discovery::write` удаляет чужие записи, только если на их порт нельзя подключиться (`discovery.rs:75-79`, `listening()` — `discovery.rs:83-86`, таймаут 50 мс). Занятый порт значит «жива».
- `remove_server` по той же проверке может переписать основной `server.json` записью соседа, на чьём порту кто-то слушает (`discovery.rs:104-113`). Про этот путь в отчёте не было.
- Основной `server.json` после падения не очищается совсем, пока сервер не стартует снова или не остановится штатно.

Где именно проблема: «жив ли сервер» определяется по занятости порта, а не по тому, что на порту отвечает наша IDE, и токен отправляется до любой проверки личности собеседника.

## Что меняем

Конкретного решения не выбираем, это решит design при взятии в работу. Направления:

- Перед отправкой токена убедиться, что на порту наш сервер. Нужен способ, который не требует секрета заранее: например, запрос без токена, на который сервер отвечает подписью, известной только по файлу discovery. Совместимость с уже выпущенными IDE (у них такого ответа нет) надо решить отдельно.
- Дополнительно сверять `pid` из записи: жив ли процесс и тот ли это процесс. По одному `pid` решать нельзя: номера переиспользуются, а между проверкой и подключением остаётся окно.
- Удалять заведомо устаревшие записи при чтении (`candidates`) и в `Discovery::write`, а не только по отказу порта.

## Не меняется

- Формат файлов discovery для старых клиентов, пока design не решит иначе.
- Поведение моста и сервера при штатной работе одной IDE.
- Настройка «фиксированный токен» и её значение по умолчанию.

## Критерий проверки

- Тест: запись с мёртвым `pid`, порт занят тестовым listener, не отвечающим как OpenIDEA. `candidates` её не возвращает, мост не шлёт на порт ни одного запроса с токеном. Не гоняли.
- Тест: тот же порт слушает настоящий сервер текущей IDE, мост работает как раньше. Не гоняли.
- Реальная эксплуатация, в том числе на Windows, не проверялась.

## Открытые вопросы

- Как подтвердить подлинность сервера, не меняя протокол для существующих клиентов? Если протокол меняется, нужен design и delta в спеке протокола.
- Как надёжно проверять «процесс OpenIDEA» по `pid` на macOS, Linux и Windows? Windows не смотрели.
- Нужно ли отдельно решать утечку тела запросов, когда токен уже мёртв (без `fixed_token`)? Мы считаем, что да, это тот же механизм.
- Другие места, где `listening()` решает судьбу записи, кроме `write` и `remove_server`, не искали.

## Решение

- Решение: берём с поправкой.
- Приоритет: P0 (по Codex, безопасность), сложность M–L.
- Поправки по разбору Codex: проверки `pid` недостаточно (переиспользование номеров, окно между проверкой и подключением), нужна проверка подлинности сервера до передачи секрета. Без `fixed_token` мост всё равно отдаёт чужому процессу тело запроса.
- Зависимости: затрагивает `ide-mcp/{stdio,discovery,server}.rs`; в том же пакете `review-agents-minor-fixes` есть пункт 2 (`take_events` в `stdio.rs`), конфликты правок возможны. Пункт 4 из `review-agents-minor-fixes` переносится сюда.
- Не проверено: эксплуатация, совместимость новой проверки с существующими клиентами, проверка `pid` на трёх ОС.
- Вопрос мейнтейнеру: нужен ли отдельный канал безопасности для публикации? Утечка действующего токена — уязвимость, issue лучше открывать приватно (security advisory), а не в публичном трекере. Сами ничего не публикуем, текст ниже подготовлен на случай, если решите открывать issue.

## Текст для GitHub issue

Title: MCP stdio bridge sends the bearer token and request bodies to whoever holds the port of a stale discovery entry

**Summary**

The discovery entry of a crashed IDE stays on disk, and liveness is judged by whether the port accepts a TCP connection. Another local process that binds the port receives the bridge's requests, including the kept token when "fixed token" is on. Found by code reading; exploitation not reproduced.

**Mechanism**

1. The IDE writes `mcp/server.json` and `mcp/servers/<pid>-<port>.json` with the token (`crates/ide-mcp/src/discovery.rs:67-72`); they are removed only on a clean stop (`crates/ide-mcp/src/server.rs:218`).
2. The IDE crashes; the entries stay. Another local process binds the port (no privileges needed above 1024).
3. `Discovery::candidates` returns the primary entry and every entry in `servers/` without any liveness check (`discovery.rs:123-134`); `Discovery::write` and `remove_server` keep an entry whenever `listening()` connects (`discovery.rs:75-79`, `83-86`, `104-113`).
4. `openidea --mcp-stdio` POSTs to that address with `Authorization: Bearer <token>` and the agent's MCP messages (`crates/ide-mcp/src/stdio.rs:391-406`); with several candidates `serves_project` probes each of them (`stdio.rs:330-342`).
5. With `fixed_token` (default off, `crates/ide-core/src/settings.rs:807`) the token is kept in `mcp/token` and reused by the next IDE start (`discovery.rs:29-39`, `crates/ide-host/src/mcp/service.rs:121-129`), so the leaked token stays valid.

**Expected vs actual**

- Expected: the bridge sends the token and request bodies only to an OpenIDEA server it has authenticated.
- Actual: any process listening on the recorded port receives them.

**Proposed fix**

- Authenticate the server before sending the token (an unauthenticated challenge the server answers with something derivable only from the discovery data); keep old IDEs working or version the check.
- Check that the recorded `pid` is a live OpenIDEA process, as a second signal only (pid reuse, check/connect race).
- Drop provably stale entries in `candidates` and `Discovery::write`.

**How to verify**

- Test: entry with a dead `pid`, port bound by a test listener that does not speak MCP; the bridge sends nothing with the token and `candidates` does not offer the entry.
- Test: a live server of the current IDE still works through the bridge.
- Not run yet; behaviour on Windows not checked.
