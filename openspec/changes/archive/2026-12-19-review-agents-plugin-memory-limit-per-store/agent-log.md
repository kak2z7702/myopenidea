# Журнал apply: review-agents-plugin-memory-limit-per-store

Рабочий worktree: .worktrees/rv-plugin-memory, ветка fix/review-plugin-memory-limit (от main 834e16c5f).

## Задача 1.1 — замер (выполнен оркестратором, только разбор секций)

Разобрано 62 `.wasm` в `crates/ide-plugin/tests/fixtures/*/dist/` (wasmparser 0.263, секции Memory и Table всех вложенных core-модулей; плагины не запускались).

| плагин (все 62 однотипны)            | число памятей          | начальный размер таблиц (элементов)                                                                                                           |
| ------------------------------------ | ---------------------- | --------------------------------------------------------------------------------------------------------------------------------------------- |
| у всех без исключения                | 1 (17 страниц, ~1 МиБ) | две таблицы; максимум по первой: 159 (api14), 158 (net-setting), 133 (ai-completion); по второй: 55 (api14), 52 (net-setting), 44 (misbehave) |
| типично (hover, search, rename, ...) | 1                      | 105-108 и 9-14                                                                                                                                |

Наибольшая сумма начальных элементов — api14: 159 + 55 = 214. До `1 << 20` запас больше чем в 4900 раз. Значение `table_elements = 1 << 20` подтверждено, не поднимаем.

## Группа 1 — group_done (2026-12-15)

done: 1.1 замер (см. выше); 1.2 `crates/ide-plugin/src/limiter.rs` (модуль tests, WAT с двумя памятями и таблицей, пока на StoreLimits). `cargo test -p ide-plugin limiter` → падают memory_growth_shares_store_budget, initial_memory_sizes_share_store_budget, large_table_growth_is_rejected_before_allocation (по assert, как ожидалось); denied_memory_growth_returns_err проходит.
Сессия Codex: 01a27a9f-b12e-7ee1-980a-c2f09c502cdd. Без остановок, продолжаю с группы 2.

## Группа 2 — group_done, дальше blocked (2026-12-15)

status: blocked (Codex: usage limit, повтор после 7:54 PM; код сам не пишу)
done: 2.1-2.5 написаны Codex (PluginLimiter, Limits::table_elements, замена в runtime.rs, ветка describe_trap, расширенный memory_limit_traps). Проверено мной: `cargo test -p ide-plugin` → все проходят (limiter 4/4 зелёные); `cargo test -p ide-host --test plugins` → 225 passed; `cargo fmt --all` без правок. 4.1 выполнен.
осталось: 3.1 (документация, 3 файла), 4.2 (clippy), 4.3 (сверка design.md), коммит. Codex отвечал на ходе «cargo check -p ide-plugin -p ide-host --tests» в момент лимита; check косвенно покрыт сборкой тестов.

## Группа 3-4 — group_done (2026-12-15)

3.1 доки написал Codex (новая сессия, прежняя упала на rollout); `npx mint broken-links` в docs/ → без битых ссылок (из локального кеша, сеть недоступна). 4.2 `cargo clippy -p ide-plugin -p ide-host --all-targets -- -D warnings` → чисто. 4.3 design.md сверен: table_elements = 1<<20 подтверждён замером, WAT-тест внутри limiter.rs; deltas нет. Коммит в ветку fix/review-plugin-memory-limit.
