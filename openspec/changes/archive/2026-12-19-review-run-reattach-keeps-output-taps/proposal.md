# Не терять запись в файл, разбор ошибок Xcode и вывод для агента при переподключении к запуску

Тип — исправление ошибки. Severity medium. Нашли статическим ревью по снимку main, ничего не запускали.

## Проблема

При старте запуска мы храним для него один колбэк вывода `on_output` и один sink событий. Несколько функций IDE работают тем, что оборачивают этот колбэк или sink. При переподключении окна и при уходе последнего клиента мы подменяем колбэк и sink целиком, и обёртки пропадают.

1. `ProcessManager::start` получает колбэк клиента. Если в конфигурации включено «Save console output to file» (`extras.output_file`), он оборачивает колбэк в `tee_output` и сохраняет обёртку в `RunOutputState::on_output` (`crates/ide-run/src/process.rs:586-590`).
2. Для Xcode-запусков `ops::run::run_start` перед этим оборачивает колбэк и sink в `build_problems` (`crates/ide-host/src/ops/run.rs:861-876`). Обёртка колбэка разбирает сообщения компилятора в Problems, обёртка sink на `RunExited` дочитывает последние строки (`flush`, `crates/ide-host/src/ops/run.rs:1046-1054`).
3. Для `go mod` / `go work` `run_start` оборачивает sink, чтобы на `RunExited` сбросить кеш библиотек Go (`crates/ide-host/src/ops/run.rs:851-858`).
4. MCP-инструменты запуска передают свой `emit`, который копит вывод для агента (`crates/ide-host/src/mcp/run/configs.rs:441-459`, `:910-911`).
5. Удалённый сервер теряет последнего клиента. `Host::clients_left(.., last = true)` вызывает `ProcessManager::detach_output` (`crates/ide-host/src/lib.rs:926-929`), и тот ставит `on_output = Arc::new(|_| {})` для всех запусков (`crates/ide-run/src/process.rs:1084-1089`).
6. Либо окно вызывает `run_attach`, а тот вызывает `ProcessManager::reattach` (`crates/ide-host/src/ops/run.rs:1164-1172`). `reattach` ставит новый `on_output` из канала окна и заменяет sink на `window_sink` (`crates/ide-run/src/process.rs:1065-1080`).
7. Здесь расходится: в шагах 5 и 6 мы выбрасываем обёртки из шагов 1–4 вместе со старым колбэком. Процесс работает дальше, но файл вывода перестаёт расти, сообщения Xcode больше не попадают в Problems, `flush` на выходе не вызывается, кеш Go не сбрасывается, агент перестаёт получать вывод. Пользователь ошибки не видит.

Где именно проблема: в `RunOutputState` и в sink записи запуска побочные эффекты на весь срок запуска лежат в том же месте, что и сменяемый колбэк клиента.

## Что меняем

- Разделяем то, что живёт весь запуск, и то, что принадлежит клиенту. Например, в `RunOutputState` держим неизменяемый `tap: Option<OutputFn>` (tee в файл, разбор Problems, захват для MCP), который ставим один раз при старте, и сменяемый `client: OutputFn`. `emit` вызывает оба.
- То же для событий: обёртки sink (`flush` Problems, сброс кеша Go) ставим один раз, а `reattach` меняет только конечный sink окна.
- `reattach` и `detach_output` трогают только клиентскую часть.

Как именно разложить по типам, решим в design, когда возьмём в работу.

## Не меняется

- Буфер вывода для переподключения и порядок чанков при `reattach`.
- Формат файла вывода, разбор сообщений Xcode, поведение MCP-инструментов.
- API команд `run_start` и `run_attach`.

## Критерий проверки

Тест в `crates/ide-run/tests/integration/process.rs`:

1. Запускаем скрипт с заданным `output_file`: печатает строку, спит, печатает вторую.
2. Между строками вызываем `reattach` (и отдельным случаем `detach_output`).
3. Проверяем, что в файле обе строки.

На main тест должен падать, после фикса проходить. Пока не писали и не запускали. Для sink — аналогичный тест: после `reattach` обёртка sink, поставленная при старте, получает `RunExited`.

## Открытые вопросы

- Должен ли захват для MCP переживать `reattach` из окна? Навскидку да: агент ждёт вывод запуска, который сам начал, но это стоит подтвердить.
- Поведение на реальном удалённом хосте не проверяли.

## Текст для GitHub issue

Title: Reattaching to a run drops "Save console output to file", Xcode problem parsing and MCP output capture

**Summary**

Several features wrap a run's output callback or event sink at start: "Save console output to file", Xcode build problems, the Go library cache reset after `go mod`/`go work`, and MCP output capture. `ProcessManager::reattach` and `ProcessManager::detach_output` replace the callback (and, for `reattach`, the sink) wholesale, so these wrappers are silently lost while the process keeps running.

**Mechanism**

1. `ProcessManager::start` wraps the client callback in `tee_output` when `extras.output_file` is set and stores it in `RunOutputState::on_output` (`crates/ide-run/src/process.rs:586-590`).
2. For Xcode runs, `ops::run::run_start` wraps the callback and the sink in `build_problems` (`crates/ide-host/src/ops/run.rs:861-876`); the sink wrapper flushes the parser on `RunExited` (`crates/ide-host/src/ops/run.rs:1046-1054`).
3. For `go mod` / `go work`, `run_start` wraps the sink to call `ide_sdk::libraries::invalidate_go` on `RunExited` (`crates/ide-host/src/ops/run.rs:851-858`).
4. MCP run tools pass an `emit` closure that captures output for the agent (`crates/ide-host/src/mcp/run/configs.rs:441-459`, `:910-911`).
5. When the last remote client leaves, `Host::clients_left` calls `ProcessManager::detach_output` (`crates/ide-host/src/lib.rs:926-929`), which sets `on_output` to a no-op for every run (`crates/ide-run/src/process.rs:1084-1089`).
6. When a window calls `run_attach` (`crates/ide-host/src/ops/run.rs:1164-1172`), `ProcessManager::reattach` replaces both `on_output` and the entry's sink (`crates/ide-run/src/process.rs:1065-1080`).
7. The wrappers from steps 1-4 are gone after step 5 or 6.

**Expected vs actual**

- Expected: the output file keeps growing, Xcode messages keep reaching Problems and are flushed on exit, the Go cache is invalidated, and the agent's capture continues after a window reattaches or a remote client disconnects.
- Actual: all of these stop silently; the process keeps running and the user sees no error.

**Proposed fix**

Separate per-run side effects from the replaceable client endpoint. For example, `RunOutputState` holds a fixed `tap: Option<OutputFn>` set once at start (tee file, problem parser, MCP capture) and a replaceable `client: OutputFn`; `emit` calls both. Do the same for the event sink: keep start-time sink wrappers fixed and let `reattach` swap only the window's sink. `reattach` and `detach_output` change only the client parts.

**How to verify**

Integration test in `crates/ide-run/tests/integration/process.rs`: start a run with `output_file` set to a temp file, running a script that prints a line, sleeps, then prints a second line; call `reattach` (and, separately, `detach_output`) between the two lines; assert both lines are in the file. Expected to fail on main today. Found by code reading; the test has not been written or run yet, and the remote-host flow was not reproduced.

## Решение

- Решение: берём с поправкой
- Приоритет: P0, сложность M
- Что поправить в proposal перед apply:
  - Подтверждение частичное. `detach_output:1084–1089` уничтожает обработчик вывода, включая запись в файл, а `reattach:1065–1080` ещё и заменяет sink. Один `detach_output` не убирает Go-инвалидацию и обработчик завершения Xcode, их теряет именно `reattach`.
  - В `run_start:462–478` есть также обёртки MCP и плагинов. `split_build_log` преобразует вывод, поэтому рассылка одного сырого чанка двум получателям не годится.
  - Сохранить постоянную цепочку обработки с заменяемым конечным клиентом, включая захват MCP до окончания его запуска. Буфер при переподключении повторно не записывать.
  - Файлы: `ide-run/process.rs`, `ide-host/ops/run.rs`, `ide-host/mcp/run/configs.rs`, при необходимости `ide-host/mcp/run/agent.rs`, `crates/ide-run/tests/integration/process.rs`.
- Порядок и зависимости: после `review-run-minor-fixes` пункты 3 и 2 (`ide-run/process.rs`, `ide-terminal/lib.rs`), можно разрабатывать отдельно после согласования `Entry`. С `review-core-*` пересечение только в `Host::clients_left` в `ide-host/src/lib.rs`, отдельный путь, параллельно можно. Связан с `review-feat-a-remote-reconnect-single-flight`: исправление гонки на фронтенде не восстанавливает уничтоженные обработчики, проверять совместно, разрабатывать параллельно. Первая волна.
- Не проверено: реальный remote-сценарий. Риск высокий из-за порядка чанков и событий.
