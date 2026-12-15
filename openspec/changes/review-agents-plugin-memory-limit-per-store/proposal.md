# Лимит памяти плагина действует на каждую линейную память, а не на плагин; рост таблиц не ограничен

Тип — стабильность. Нашли при статическом ревью main; ничего не собирали и не запускали.

## Проблема

1. `Limits::memory_bytes` задокументирован как «Linear memory cap per plugin», по умолчанию 256 МиБ (`crates/ide-plugin/src/types.rs:676-677`, `694`).
2. `Runtime::instantiate` строит лимиты стора так: `StoreLimitsBuilder::new().memory_size(memory_bytes).instances(32).tables(64).memories(8).trap_on_grow_failure(true)` (`crates/ide-plugin/src/runtime.rs:1387-1393`).
3. В wasmtime 51.0.1 `memory_size` действует на каждую линейную память отдельно: «This limit is applied to each linear memory individually» (`wasmtime-51.0.1/src/runtime/limits.rs:243-250`, читали локальный исходник крейта). `memories(8)` разрешает до восьми памятей в сторе. Компонент из нескольких core-модулей (например, с адаптером или вторым модулем) может вырасти до 8 × 256 МиБ = 2 ГиБ.
4. `table_elements` не задан, а по умолчанию wasmtime его не ограничивает (`limits.rs:256-262`, `329`, `340`). Гость может просить рост таблицы на любое число элементов; хост пытается выделить под это память.
5. Здесь расходится: обещание «per plugin» из `Limits::memory_bytes` не выполняется. Один плагин, который ведёт себя плохо или содержит ошибку, может увести процесс IDE далеко за задуманный бюджет. Пулового аллокатора или других ограничений памяти в `Config` движка нет (`runtime.rs:864-866`).

Где именно проблема: в `Runtime::instantiate` используется `StoreLimits` с лимитом на одну память и без лимита на элементы таблиц.

## Что меняем

- Реализуем свой `ResourceLimiter` для `StoreData`: считаем суммарный размер всех линейных памятей стора и сравниваем с `memory_bytes`. Лимиты на число инстансов, таблиц и памятей сохраняем.
- Ставим лимит на элементы таблиц. Значение выбираем по реальным плагинам; навскидку `1 << 20`.
- Добавляем оба случая в фикстуру `misbehave`.

## Не меняется

- Значение `memory_bytes` по умолчанию и то, как его задают.
- Сообщение пользователю о trap'е при нехватке памяти (`describe_trap`), если не придётся добавить вариант для таблиц.
- Топливо, дедлайны и прерывание по эпохам.

## Критерий проверки

- Фикстура `misbehave` с двумя памятями, каждая растёт до 200 МиБ: ожидаем trap до того, как вторая дойдёт до цели.
- `table.grow` на 2^28 элементов: ожидаем trap без большого выделения памяти на хосте.
- Все существующие плагины из `plugins/` проходят свои тесты с новым лимитом таблиц.
- Тесты не писали и не гоняли; не измеряли.

## Открытые вопросы

- Есть ли среди встроенных плагинов компоненты с несколькими линейными памятями, не проверяли. Если есть, суммарный лимит может их задеть.
- Какое значение лимита элементов таблиц безопасно для больших плагинов (крупные таблицы функций у Rust-компонентов), не проверяли.

## Текст для GitHub issue

Title: Plugin memory limit applies per linear memory, not per plugin; table growth is unbounded

### Summary

`Limits::memory_bytes` is documented as a per-plugin cap, but the store uses wasmtime's `StoreLimits::memory_size`, which applies to each linear memory separately, with up to 8 memories allowed. Table elements are not limited at all. A misbehaving plugin can push the IDE far past the intended budget. Found by static review; not reproduced.

### Mechanism

1. `Limits::memory_bytes` — "Linear memory cap per plugin", 256 MiB by default (`crates/ide-plugin/src/types.rs:676-677`, `694`).
2. `Runtime::instantiate` uses `StoreLimitsBuilder::new().memory_size(memory_bytes).instances(32).tables(64).memories(8).trap_on_grow_failure(true)` (`crates/ide-plugin/src/runtime.rs:1387-1393`).
3. In wasmtime 51.0.1, `memory_size` "is applied to each linear memory individually" (`src/runtime/limits.rs:243-250`), so a multi-module component can reach 8 × 256 MiB = 2 GiB.
4. `table_elements` is not set; wasmtime's default is unlimited (`limits.rs:256-262`). A large `table.grow` becomes a host-side allocation attempt.
5. The engine `Config` sets no other memory bounds (`runtime.rs:864-866`).

### Expected vs actual

- Expected: one plugin's total linear memory stays within `memory_bytes`; tables are bounded.
- Actual: up to 8 × `memory_bytes`, and unbounded tables.

### Proposed fix

- Implement a `ResourceLimiter` that tracks the sum of all memories in the store against `memory_bytes`, keeping the instance/table/memory count limits.
- Set a table-element limit (e.g. `1 << 20`, to be checked against real plugins).
- Add both cases to the `misbehave` fixture.

### How to verify

- `misbehave` fixture with two memories each growing to 200 MiB: expect a trap before the second reaches its target.
- `table.grow` by 2^28 elements: expect a trap.
- Existing plugins still pass. Not run; not measured.

## Решение

- Решение: берём с поправкой
- Приоритет: P0, сложность M
- Что поправить в proposal перед apply:
  - Ввести суммарный бюджет памяти и таблиц на store с учётом первоначальных выделений, отказов роста и `memory_grow_failed` / `table_grow_failed`. Действующие ограничения количества объектов сохранить.
  - Значение `1 << 20` для таблиц не обосновано совместимостью с реальными плагинами. Проверить до фиксации.
  - Фикстура: `crates/ide-plugin/tests/fixtures/misbehave/{src/lib.rs,plugin.toml}` и её артефакты.
- Порядок и зависимости: `ide-plugin/runtime.rs` (`Runtime::instantiate`, `StoreData`), `types.rs`. Делать до `review-agents-plugin-stderr-pipe-full`, параллельно нежелательно: совпадают и код, и фикстура. Первая волна.
- Не проверено: фактическое потребление RSS (2 ГиБ расчётный предел линейных памятей), совместимость лимита таблиц с реальными плагинами.
