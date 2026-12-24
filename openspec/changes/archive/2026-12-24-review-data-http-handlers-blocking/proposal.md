# Запускать обработчики ответа HTTP-клиента на blocking-пуле, а не на воркере tokio

Тип — стабильность (нарушение правила про долгую работу на потоке команды). Severity по ревью — medium.

## Проблема

Нашли при статическом ревью снимка `main`. По коду подтверждено, задержку других задач не замеряли.

1. В запросе один или несколько обработчиков `> {% … %}` или `> handler.js`, ответ — JSON на 16 МБ.
2. `http_execute` — асинхронная команда Tauri, она выполняется на воркере tokio и ждёт `execute_prepared` (`crates/ide-host/src/ops/http.rs:133`). MCP-инструмент запуска запроса делает то же (`crates/ide-host/src/mcp/http.rs:251`).
3. `execute_prepared` асинхронная, но вызывает `script::run_handlers` прямо в своём теле (`crates/ide-http/src/lib.rs:142-170`, вызов на строках 166-167).
4. `run_handlers` для каждого обработчика читает файл блокирующим `std::fs::read_to_string` (`crates/ide-http/src/script.rs:128-136`), сериализует весь ответ, до 16 МБ, в JS-прелюдию (`script.rs:207-218`), создаёт рантайм QuickJS и выполняет скрипт с бюджетом 500 мс (`script.rs:28`, `script.rs:141-205`). Комментарий в коде прямо говорит: «Handlers run on the request's thread» (`script.rs:152`).
5. Здесь расходится: всё это идёт на воркере tokio, а не на blocking-пуле. Запрос с несколькими обработчиками держит воркер N раз по 500 мс плюс сериализацию, и все остальные асинхронные команды и задачи на этом воркере ждут. Скрипты перед запросом уже идут через `spawn_blocking` (`lib.rs:114`, `ops/http.rs:115`), а обработчики ответа нет. CLAUDE.md требует: «Long work never blocks the UI thread or a Tauri command thread: use spawn_blocking/rayon».

Где именно проблема: `execute_prepared` выполняет синхронный JS и дисковое чтение внутри async-функции.

## Что меняем

Оборачиваем `script::run_handlers` в `tokio::task::spawn_blocking`: переносим внутрь `handlers`, `response`, `globals` и `base_dir`, забираем результат и обновлённые globals, так же как сделано для `prepare_run`.

## Не меняется

- Порядок обработчиков, бюджет 500 мс, логи, тесты и ошибки в результате.
- Как обработчики меняют globals и как эта разница применяется после запроса.

## Критерий проверки

Тест на current-thread рантайме: обработчик `while (true) {}` и параллельно задача-тикер. Во время 500 мс обработчика тикер продолжает тикать. До фикса тест должен падать. Не замеряли.

## Открытые вопросы

- `HttpResponse` и globals придётся клонировать или переносить в замыкание. Для ответа в 16 МБ это лишняя копия; можно переносить по значению и возвращать обратно. Решаем при реализации.

## Сверка 2026-12-22

Живо, польза низкая. Сверяли по upstream/main 87f5a2882, задержку не замеряли.

- Блокируется один воркер tokio, цепочка прерывается на первой ошибке, поэтому таймаут 500 мс случается не больше одного раза за запрос. Заметно это на больших ответах и тяжёлых скриптах.
- В той же функции работа с cookie уже идёт через `spawn_blocking` (`crates/ide-http/src/lib.rs:153-162`, #12215), правка повторяет соседний код.
- С PR #10743 общий файл `crates/ide-http/src/lib.rs`, но другие места (он правит `prepare_unchecked`), конфликта не ждём.

## Текст для GitHub issue

Title: HTTP Client: response handler scripts run synchronously on an async runtime worker

**Summary**

`execute_prepared` is `async` but calls `script::run_handlers` inline. Each handler does a blocking file read, serialises the whole response (up to 16 MB) into JS source and evaluates QuickJS for up to 500 ms — all on a tokio worker. Pre-request scripts already use `spawn_blocking`; response handlers do not. Confirmed by static review; impact on other tasks not measured.

**Mechanism**

1. A request has one or more `> {% … %}` handlers and returns a 16 MB JSON body.
2. `http_execute` (async Tauri command) awaits `execute_prepared` (`crates/ide-host/src/ops/http.rs:133`); the MCP tool does the same (`crates/ide-host/src/mcp/http.rs:251`).
3. `execute_prepared` calls `run_handlers` directly (`crates/ide-http/src/lib.rs:123-138`).
4. For each handler: blocking `std::fs::read_to_string` (`crates/ide-http/src/script.rs:128-136`), prelude with the serialised response (`script.rs:207-218`), QuickJS evaluation with a 500 ms budget (`script.rs:28, 141-205`; comment at `script.rs:152`: "Handlers run on the request's thread").
5. The tokio worker is blocked for N × 500 ms plus serialisation, delaying every other async command and task on it. This contradicts the project rule "Long work never blocks the UI thread or a Tauri command thread: use spawn_blocking/rayon".

**Expected vs actual**

- Expected: handlers run on the blocking pool, like pre-request scripts (`lib.rs:114`, `ops/http.rs:115`).
- Actual: handlers run on the async worker.

**Proposed fix**

Run `script::run_handlers` inside `tokio::task::spawn_blocking`, moving `handlers`, `response`, `globals` and `base_dir` in and taking the result and updated globals out, like `prepare_run`.

**How to verify**

Test on a current-thread runtime with a `while (true) {}` handler and a ticking task: the ticker must keep ticking during the 500 ms. Not measured.

## Решение

- Решение: берём
- Приоритет: P2, сложность S
- Что поправить в proposal перед apply:
  - Desktop и MCP оба идут через `execute_prepared`, поэтому править там. Перенести выполнение в `spawn_blocking`, передав владение ответом и globals, вернуть результат без лишней копии тела. Сохранить порядок и обработку ошибок через `IdeResult`.
  - Уточнить в тексте: бюджет каждого обработчика 500 мс, при ошибке цепочка прекращается, поэтому несколько таймаутов подряд из одного запуска не гарантированы; блокируется один worker.
  - Риск низкий.
- Порядок и зависимости: после срочных пунктов группы; согласовать владение `PreparedRun` и `HttpExchange` с `review-data-http-file-body-size` (общий `ide-http/src/lib.rs`), параллельно можно. Файлы: `ide-http/src/{lib.rs,script.rs}`.
- Не проверено: зависание всего приложения; частота тяжёлых пользовательских обработчиков.

## Итог

Дата: 2026-12-24. Код читали на upstream/main 0fa5739f7, ничего не собирали и не запускали.

Вердикт: не делаем.

Причина: занят один поток из пула и не дольше 500 мс за запрос, замера заметной задержки нет.

Что осталось реальным, но не стоит PR:

- Обработчик ответа выполняется на потоке tokio. Если мы будем править `execute_prepared` по другому поводу, стоит перенести его в `spawn_blocking`.
