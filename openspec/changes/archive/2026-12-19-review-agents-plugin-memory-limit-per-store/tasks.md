Задачи заводим, когда change берём в работу. Порядок обязателен: сначала тест, который падает, потом исправление. Делаем до `review-agents-plugin-stderr-pipe-full`.

## 1. Замер таблиц и тест, который падает (crate ide-plugin)

- [x] 1.1 Прочитать начальные размеры таблиц и число памятей у всех `.wasm` в `crates/ide-plugin/tests/fixtures/*/dist/` (только разбор секций, например `wasm-tools print`, плагины не запускать); результат записать в `agent-log.md` и в раздел 2 `design.md` вместо «не проверяли». Проверка: в журнале есть таблица «плагин, число памятей, начальный размер таблицы»; значение `table_elements` либо подтверждено, либо поднято.
- [x] 1.2 Добавить в `crates/ide-plugin/src/limiter.rs` модуль `tests` с core-модулем на WAT (две памяти по 1 страницы, таблица, функции роста). Пока лимитера нет, хелпер в тестах строит `StoreLimits` ровно как сейчас в `instantiate`. Тесты: «две памяти по 200 МиБ при `memory_bytes` 256 МиБ: вторая не вырастает», «начальные размеры двух памятей входят в сумму», «`table.grow` на 2^28 элементов отказывает без выделения», «отказ роста возвращает Err». Проверка: `cargo test -p ide-plugin limiter` → тесты на сумму памятей и на таблицы падают, тест «отказ возвращает Err» проходит.

Точка остановки: тесты падают по ожидаемой причине. Дальше только после этого.

## 2. Лимитер (crate ide-plugin)

- [x] 2.1 Создать `PluginLimiter` в `crates/ide-plugin/src/limiter.rs` по разделу 1 `design.md`, подключить `mod limiter;` в `lib.rs`. Проверка: `cargo test -p ide-plugin limiter` → все тесты группы 1 проходят после замены хелпера на `PluginLimiter`.
- [x] 2.2 Добавить `Limits::table_elements` (по умолчанию `1 << 20`, значение после замера из 1.1) и поправить комментарий у `memory_bytes`: сумма всех линейных памятей (`crates/ide-plugin/src/types.rs`). Проверка: `cargo check -p ide-plugin -p ide-host --tests` → без ошибок, в том числе `ide-host/tests/integration/plugin_syntax_decorations.rs`.
- [x] 2.3 Заменить `store_limits` в `StoreData` и сборку в `Runtime::instantiate` на `PluginLimiter`, `store.limiter(|d| &mut d.limiter)` (`crates/ide-plugin/src/runtime.rs`). Проверка: `cargo test -p ide-plugin` → весь crate проходит.
- [x] 2.4 Добавить ветку для таблиц в `describe_trap` и тест на текст причины для памяти и таблицы (`runtime.rs`, модуль `tests`). Проверка: `cargo test -p ide-plugin describe_trap` → оба текста содержат число лимита.
- [x] 2.5 Расширить `memory_limit_traps` проверкой текста причины с лимитом (`crates/ide-host/tests/plugins.rs`). Проверка: `cargo test -p ide-host --test plugins memory_limit_traps` → проходит.

## 3. Документация

- [x] 3.1 В таблице Limits написать, что 256 MiB — сумма всех линейных памятей плагина, и добавить строку про элементы таблиц: `docs/en/plugins/architecture.mdx`, `docs/zh/plugins/architecture.mdx`, раздел про память около строки 4023 в `plugins/README.md`. Проверка: `npx mint broken-links` в `docs/` → без ошибок.

## 4. Проверка и остановка

- [x] 4.1 `cargo test -p ide-plugin` (crate целиком) и `cargo test -p ide-host --test plugins` → проходят.
- [x] 4.2 `cargo fmt --all`, затем один раз `cargo clippy -p ide-plugin -p ide-host --all-targets -- -D warnings` → без предупреждений.
- [x] 4.3 Сверить `design.md` с итогами: значение `table_elements`, замер из 1.1, отклонение про WAT-тест. `wit/` не менялся: `plugins/build.sh` и `dist/` не нужны. Deltas нет (`skip_specs: true`); если при apply выяснится, что лимиты вошли в спеку, завести delta и поменять флаг.

Точка остановки: после 4.2 не коммитить и не заводить `review-agents-plugin-stderr-pipe-full`, пока пользователь не принял результат.
