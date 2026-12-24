# Задачи

Crates: `ide-jsonrpc`, `ide-host`, `src-tauri` (пакет `openidea`). Сначала прочитать `design.md` и `specs/remote-diagnostics/spec.md`; где proposal расходится с design, верен design.

Правила для всех задач:

- Работаем только в worktree из 1.1.
- Любой `cargo build`, `clippy`, `nextest` — под блокировкой на доске `/Users/alex/GolandProjects/myopenidea/.agents-2026-12-22.md` (после полуночи — файл с новой датой). Прочитать доску: если последний `lock` на `heavy-build` не снят, ждать. Потом дописать через `>>` строку `HH:MM | remote-diagnostics-apply | lock | heavy-build (что запускаю)`, после прогона — такую же с `unlock`.
- `CARGO_TARGET_DIR` не выставлять.
- Комментарии на английском, короткие, про причину, без истории правок.
- Не коммитить без просьбы координатора, не пушить, PR не открывать.

## 1. Подготовка

- [x] 1.1 Из `/Users/alex/GolandProjects/myopenidea`: `git fetch upstream && git worktree add --no-track -b fix/remote-diagnostics-coalescing .worktrees/remote-diagnostics-coalescing upstream/main`, затем `mkdir -p .worktrees/remote-diagnostics-coalescing/dist` (без неё не собирается `src-tauri`, в CI делают так же). `pnpm install` не нужен. Проверка: `git -C .worktrees/remote-diagnostics-coalescing branch --show-current` → `fix/remote-diagnostics-coalescing`; `git status --short` там же → пусто.
- [x] 1.2 Записать `start` на доску: ветка и файлы `crates/ide-jsonrpc/src/lib.rs`, `crates/ide-host/src/{coalesce,lib,rpc,clients}.rs`, `crates/ide-host/src/web_server/mod.rs`, `crates/ide-host/src/bin/server.rs`, `src-tauri/src/{events,state}.rs`. Проверка: `tail -3` доски → строка есть.

## 2. Тесты, которые доказывают отключение

Клиент в тестах не мёртвый, а медленный: пока идёт всплеск, он не читает, потом вычитывает всё. Часы обычные, не `start_paused`: всплеск занимает миллисекунды, до таймаута записи в 10 секунд далеко. Приёмник окна тест берёт из маленькой функции `sink_under_test`. До правки она возвращает нынешний приёмник, в группе 4 её переводят на `window_sinks`, больше в тесте ничего не меняется.

- [x] 2.1 `crates/ide-host/src/rpc.rs`, модуль `tests`: `a_burst_of_diagnostics_does_not_disconnect_a_slow_stdio_client`. Соединение как в `stdio_write_timeout_does_not_fire_while_bytes_are_accepted` (`serve`, `tokio::io::duplex`, `initialize`). Отправить диагностику 5000 разных файлов, по одному элементу. Подождать 100 мс (переполнение только отменяет токен, соединение закрывает фоновая задача) и проверить, что `peer.is_closed()` — `false`. Потом читать `ide_jsonrpc::framing::read_message`, пока не придут все 5000 путей, с общим пределом 30 секунд. Проверка: `cargo nextest run -p ide-host a_burst_of_diagnostics_does_not_disconnect_a_slow_stdio_client` → падает: соединение закрыто.
- [x] 2.2 `crates/ide-host/src/clients.rs`, модуль `tests`: то же для демона, `a_burst_of_diagnostics_does_not_disconnect_a_slow_daemon_client`. `Clients::default()`, `Peer::connect_bounded` с таймаутом 60 секунд, `clients.add(peer, ClientKind::Desktop(Some("laptop".into())))`, окно `laptop|main`. Проверка: `cargo nextest run -p ide-host a_burst_of_diagnostics_does_not_disconnect_a_slow_daemon_client` → падает.
- [x] 2.3 `crates/ide-host/src/web_server/mod.rs`, модуль `tests`: то же для веба, `a_burst_of_diagnostics_does_not_disconnect_a_slow_browser`. Обвязка из `stopped_reader_is_unsubscribed_within_the_outbound_byte_budget`: через 100 мс после всплеска `window_subscribers(&hub, "main") == 1`, потом клиент получает все пути. Проверка: `cargo nextest run -p ide-host a_burst_of_diagnostics_does_not_disconnect_a_slow_browser` → падает.
- [x] 2.4 Сохранить вывод для PR. Проверка: `cargo nextest run -p ide-host --no-fail-fast -E 'test(a_burst_of_diagnostics)' > /tmp/remote-diagnostics-before.txt 2>&1` → три падения, в журнале «outbound queue full».

Точка остановки: тесты падают из-за переполнения очереди. Если хоть один проходит, остановиться и сообщить координатору.

## 3. Общий модуль

- [x] 3.1 `Peer::has_write_room` в `crates/ide-jsonrpc/src/lib.rs` по решению 3. Тест в `tests.rs` рядом с `a_full_queue_disconnects_without_blocking_the_event_producer`: свежая очередь — `true`, после `WRITE_SLOTS / 2` уведомлений — `false`, после `kill` — `true`, у `Peer::connect` — всегда `true`. Проверка: `cargo nextest run -p ide-jsonrpc write_room` → проходит.
- [x] 3.2 Создать `crates/ide-host/src/coalesce.rs` по решениям 1, 2 и 4, подключить `pub mod coalesce;` в `lib.rs`. Перенести из `src-tauri/src/events.rs` `DiagnosticKey`, `PendingDiagnostics`, `coalescing_sink`, константы, их тесты (`coalesces_diagnostics_by_path_and_source`, `immediate_events_flush_pending_events_first`, `lifecycle_events_remain_immediate`, `diagnostic_buffer_cap_flushes_without_dropping`) и `diagnostics_coalescing_benchmark`. Утверждения в тестах не менять. Проверка: `cargo nextest run -p ide-host coalesce::` → проходят.
- [x] 3.3 Новые тесты в `coalesce.rs`, `room` управляется `AtomicBool` или счётчиком:
  - нет места: диагностика не уходит, повтор того же ключа заменяет её; место появилось — приходит одна, последняя;
  - последняя пустая диагностика доходит;
  - нет места, пришло другое событие: оно уходит сразу, диагностика — после появления места;
  - место кончилось посреди `drain`: остаток уходит следующим кругом, ничего не потеряно и не повторено;
  - два приёмника одного окна из `WindowSinks` при занятой очереди: старая диагностика не приходит после новой;
  - приёмник уничтожен, пока диагностика ждёт: она всё равно доходит;
  - гонка: четыре потока, у каждого свои 50 ключей, по 1000 публикаций вперемешку с другими событиями, номера растут внутри ключа. Последний номер каждого ключа дошёл, номера ключа не убывают.

  Проверка: `cargo nextest run -p ide-host coalesce::` → все проходят; `cargo nextest run -p ide-host coalesce:: --stress-count 20` → без падений (если версия nextest не знает флаг, повторить команду 20 раз в цикле).

- [x] 3.4 `src-tauri`: `events.rs` без перенесённого кода, `state.rs` импортирует `ide_host::coalesce::coalescing_sink`. Проверка: `cargo check -p openidea --all-targets` → собирается; `grep -c "PendingDiagnostics" src-tauri/src/events.rs` → 0.

## 4. Подключение на сервере

- [x] 4.1 Stdio: `rpc::window_sinks` и `Mode::Stdio` в `bin/server.rs`; `sink_under_test` из 2.1 перевести на неё. Проверка: `cargo nextest run -p ide-host a_burst_of_diagnostics_does_not_disconnect_a_slow_stdio_client` → проходит.
- [x] 4.2 Демон: `Clients::target`, `Clients::window_sinks`, `Mode::Daemon`; `sink_under_test` из 2.2. Проверка: тест 2.2 и `cargo nextest run -p ide-host clients::` → проходят.
- [x] 4.3 Веб: место у `SessionOut` и `WebEventHub`, `window_sinks`, `start`; `sink_under_test` из 2.3. Проверка: тест 2.3 и `cargo nextest run -p ide-host web_server::` → проходят, в том числе `stopped_reader_is_unsubscribed_within_the_outbound_byte_budget`.
- [x] 4.4 Мёртвого клиента отключаем по-прежнему. Проверка: `cargo nextest run -p ide-host stdio_client_that_stops_reading_disconnects_when_a_write_stalls` → проходит без правки теста.

## 5. Замер

- [x] 5.1 Перенесённый бенчмарк расширить серверным случаем: 2000 файлов по 10 раундов, получатель принимает 200 событий и «занят» 20 мс. Печатать, сколько событий дошло без схлопывания и со схлопыванием. Проверка: `cargo test -p ide-host --release diagnostics_coalescing_benchmark --lib -- --ignored --nocapture`, три раза → числа записать в отчёт, итоговое состояние совпадает.

## 6. Итоговые проверки

- [x] 6.1 Проверка: `cargo fmt --all --check` → без вывода.
- [x] 6.2 Проверка: `cargo clippy -p ide-jsonrpc -p ide-host -p openidea --all-targets -- -D warnings` → без предупреждений.
- [x] 6.3 Проверка: `cargo nextest run -p ide-jsonrpc -p openidea` → проходят.
- [x] 6.4 Проверка: `cargo nextest run -p ide-host --no-fail-fast` → новых падений нет. Каждое падение повторить на чистом `upstream/main` и записать результат; `distribution::*mirror*` раньше падали из-за HTTP 404.
- [x] 6.5 Вывод после правки. Проверка: `cargo nextest run -p ide-host --no-fail-fast -E 'test(a_burst_of_diagnostics)' > /tmp/remote-diagnostics-after.txt 2>&1` → три теста проходят.
- [x] 6.6 Типы IPC не менялись. Проверка: `git diff --stat upstream/main -- src wit` → пусто, `gen:bindings` не нужен.
- [x] 6.7 Настоящий `openidea-server`: для удалённой разработки `CLAUDE.md` просит проверку на реальном сервере. `cargo build -p ide-host --bin openidea-server`, затем `cargo nextest run -p ide-host --test integration remote` и тесты демона `-E 'test(daemon)'`. Проверка: проходят. Ручную проверку в окне настольной IDE на SSH-хосте не делаем: хост выбирает пользователь. Отметить это в отчёте.
- [x] 6.8 Проверка: `openspec validate review-core-remote-diagnostics-coalescing --strict` → valid; у каждого сценария спеки есть тест.
- [x] 6.9 Снять блокировку, записать `done`, отдать координатору список файлов, числа из 5.1 и пути к `/tmp/remote-diagnostics-{before,after}.txt`. Проверка: `git status --short` в worktree → только файлы из 1.2 и тесты `ide-jsonrpc`.
