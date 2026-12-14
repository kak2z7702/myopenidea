# Тестовый DaemonGuard не останавливает демон

## Тип

Фикс по тестовому коду, issue l0ng-ai/openidea#10114. Поведение продукта не меняется, поэтому deltas не заводим (`skip_specs: true` в `.openspec.yaml`).

## Проблема

Тесты в `crates/ide-host/tests/integration/remote_daemon.rs` поднимают постоянный `openidea-server --daemon`. `DaemonGuard` должен останавливать его при выходе из теста, но демон остается жить.

Как это происходит по шагам:

1. Тест заводит `DaemonGuard` с путем к сокету демона.
2. Тест заканчивается, и `Drop` у guard подключается к сокету, передает хеш сборки и получает `A` (attached).
3. Демон заводит это соединение в состоянии `Pending` (`crates/ide-host/src/daemon.rs`).
4. Guard сразу шлет `shutdown`, без `initialize`.
5. Здесь проблема: для `Pending` обработчик `shutdown` (`crates/ide-host/src/rpc.rs`) отвечает успехом, но возвращает «не останавливаться».
6. Guard дочитывает ответ и выходит, а демон продолжает работать.

На коммите `1389d9510` после каждого прогона теста оставался один демон.

## Что меняем

Guard перед `shutdown` отправляет `initialize` с `rpc::PROTOCOL_VERSION` и дожидается ответа. После этого соединение считается десктопным, и `shutdown` останавливает демон. Правим только `crates/ide-host/tests/integration/remote_daemon.rs`.

## Не меняется

- Код `openidea-server`: обработка `shutdown` и `initialize`, протокол.
- Сценарии и проверки самих тестов.

## Критерий проверки

- `cargo fmt --all --check` и `cargo clippy -p ide-host --all-targets -- -D warnings` проходят.
- `cargo nextest run -p ide-host --test integration -E 'test(/^remote_daemon::/)'` проходит.
- Через 10 секунд после прогона не появилось новых процессов `openidea-server --daemon`.

## Вне объёма

- Должен ли сервер отвечать ошибкой на `shutdown` до `initialize`.
- Остановка демонов в других тестах.
