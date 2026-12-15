# Claude Code shim запускает `claude --version` на каждый `initialize` без таймаута и кэша

Тип — производительность и стабильность. Нашли при статическом ревью main; ничего не собирали, не запускали и не замеряли.

## Проблема

1. Каждое подключение задачи Claude шлёт shim'у ACP-запрос `initialize`. Обработчик `Shim::handle` синхронный: он сам вызывает `rt.block_on` для других методов, значит идёт на потоке обработчика запросов, а не в async-задаче (`crates/ide-agent/src/native/claude/mod.rs:532-548`, `764-771`).
2. Ответ `initialize` включает `agentInfo.version`, и за ним shim вызывает `self.version()` (`mod.rs:547`).
3. `Shim::version` собирает `claude --version` (с префиксом аргументов, если программа — `node`) и вызывает `.output()` (`mod.rs:515-530`). Таймаута нет, кэша нет, своей группы процессов нет.
4. Здесь расходится первое: `claude` — CLI на Node, так что каждый старт задачи платит полный запуск Node до того, как клиент сможет создать сессию. Навскидку это сотни миллисекунд, не измеряли.
5. Здесь расходится второе: если обёртка зависла (ждёт блокировку, задаёт вопрос, первый запуск бинаря на macOS проходит проверку), `initialize` не отвечает никогда. Задача остаётся в состоянии «Starting», поток обработчика занят.
6. Для остальных агентов эту ловушку уже закрыли: `native::cached_version_of` кэширует версию на 60 с, делает single-flight по пути, ждёт не больше `VERSION_PROBE_TIMEOUT` = 5 с и убивает дерево процесса по таймауту (`crates/ide-agent/src/native/mod.rs:27-31`, `150-205`).

Где именно проблема: `Shim::version` (`mod.rs:515-530`) запускает внешнюю программу синхронно на пути `initialize`, без таймаута и кэша.

## Что меняем

- Вычисляем версию shim'а с ограничением в 5 с и убийством дерева по таймауту, как `version_of` в `native/mod.rs`.
- Кэшируем результат на время жизни shim'а (или через общий кэш `cached_version_of`), чтобы повторные `initialize` не запускали процесс.
- Простейший вариант: считаем версию один раз лениво в фоне при создании shim'а, а `initialize` отдаёт то, что уже есть, или `null`.

## Не меняется

- Формат ответа `initialize` и поле `agentInfo.version` (оно и сейчас может быть `null`).
- Окружение и рабочая папка, в которых вызывается `claude --version` (`shell_env_in(cwd)`, `config.env`, префикс для `node`).

## Критерий проверки

- Фейковый `claude`, который на `--version` спит 60 с: `initialize` отвечает не позже чем через 5 с, версия — `null`. Тест пока не писали.
- Время от «новая задача Claude» до ответа на первый `session/new` по меткам в логе до и после. Не измеряли.

## Открытые вопросы

- Напрямую переиспользовать `cached_version_of` не получится: он возвращает `Vec<u64>`, берёт `shell_env()` без папки проекта и не знает про префикс аргументов для `node`. Делаем общий хелпер с таймаутом или отдельный кэш в shim'е? Склоняемся к общему хелперу запуска с таймаутом и отдельному кэшу строки версии.
- Где версия используется на стороне клиента (только для показа или для решений по возможностям), не проверяли.

## Текст для GitHub issue

Title: Claude Code shim runs `claude --version` on every `initialize` with no timeout and no cache

### Summary

`Shim::version` runs `claude --version` via `.output()` while answering ACP `initialize`. Every Claude task start pays a Node CLI start-up first, and a hanging wrapper blocks `initialize` forever. The generic agent version probe already has a cache and a 5 s timeout; the shim doesn't use it. Found by static review; not measured.

### Mechanism

1. Each Claude task connection sends `initialize`; `Shim::handle` is synchronous (`crates/ide-agent/src/native/claude/mod.rs:532-548`, `764-771`).
2. The reply includes `agentInfo.version`, computed by `self.version()` (`mod.rs:547`).
3. `Shim::version` builds `claude --version` and calls `.output()` (`mod.rs:515-530`): no timeout, no cache, no process group.
4. A Node CLI start-up is paid on every task start.
5. If the wrapper hangs (a lock, a prompt, the first-run assessment on macOS), `initialize` never answers and the task stays in "Starting".
6. `native::cached_version_of` already handles this for other agents: 60 s cache, single-flight, 5 s `VERSION_PROBE_TIMEOUT`, kill on timeout (`crates/ide-agent/src/native/mod.rs:27-31`, `150-205`).

### Expected vs actual

- Expected: `initialize` answers promptly; the version probe is cached and bounded.
- Actual: one `claude --version` per `initialize`, unbounded in time.

### Proposed fix

Compute the shim's version with a bounded probe (5 s, kill the tree on timeout) and cache it per shim, or compute it once lazily off the request path. Note that `cached_version_of` can't be reused as is: it returns parsed numbers, uses `shell_env()` without the project folder, and doesn't handle the `node` argument prefix.

### How to verify

- A fake `claude` that sleeps 60 s on `--version` must not delay `initialize` past 5 s (test not written yet).
- Time from "new Claude task" to the first `session/new` reply, from log timestamps, before and after. Not measured.

## Решение

- Решение: берём с поправкой
- Приоритет: P1, сложность S
- Что поправить в proposal перед apply:
  - Кэш внутри `Shim` мало помогает, потому что новый `Shim` создаётся при каждом `connect`. Нужен ограниченный общий кэш с ключом из программы, аргументов, рабочего каталога и окружения, без смешивания локальных и удалённых запусков.
  - `version_of` после `try_wait` вызывает `wait_with_output()` без дедлайна. Ограничить весь цикл, включая чтение труб. Особенно важно для `connect_remote`.
  - Затронутые файлы: `ide-agent/native/claude/mod.rs`, `ide-agent/native/mod.rs`, при общем решении `ide-core/cli_process.rs`.
- Порядок и зависимости: разрабатывать можно отдельно, интегрировать после guard из `review-agents-claude-launch-leaks-process` (общий файл `native/claude/mod.rs`). Общий механизм ожидания процессов в `ide-core/cli_process.rs` согласовать с `review-run-minor-fixes` пункт 1.
- Не проверено: блокировка всего окна не установлена, подтверждено только зависание подключения агента.
