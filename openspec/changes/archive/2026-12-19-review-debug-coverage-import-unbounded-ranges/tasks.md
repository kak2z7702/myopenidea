Задачи заводим, когда change берём в работу. Крейт один: `ide-coverage`. Не запускаем clippy во время итераций, только в последней группе. Тест, который падает до правки, пишем первым в каждой группе.

## 1. Бюджет в Accumulator (crate ide-coverage)

- [x] 1.1 Тест на `Accumulator::charge` в `crates/ide-coverage/src/lib.rs`: накопленная сумма выше предела даёт `IdeError::invalid`, переполнение `u64` не паникует, после ошибки данные не меняются. Проверка: `cargo test -p ide-coverage charge` → тест падает (метода нет).
- [x] 1.2 Добавить `spent`, `limit`, `charge`, константы `MAX_WORK`, `MAX_BLOCK_LINES`, `MAX_LINE_BRANCHES` в `Accumulator`. Проверка: `cargo test -p ide-coverage charge` → тест проходит.

Точка остановки: после группы 1 показать пользователю diff и значения констант.

## 2. Go-профиль

- [x] 2.1 Тесты в `goprofile.rs` с `mode: set` и нормальным блоком рядом: блок `1.1,4000000000.1` пропущен, нормальный остался; блок ровно на `MAX_BLOCK_LINES` строк проходит, на строку больше пропущен; суммарно выше бюджета — ошибка. Проверка: `cargo test -p ide-coverage goprofile` → новые тесты падают или не собираются.
- [x] 2.2 В `goprofile::parse`: длина диапазона включительно через `checked_sub`, пропуск, `charge(2 * span)` до цикла, результат `IdeResult<Accumulator>`; поправить вызовы в `collect` и `import` и существующие тесты. Проверка: `cargo test -p ide-coverage goprofile` → все тесты модуля проходят.

Точка остановки: после группы 2 ждать подтверждения.

## 3. JaCoCo

- [x] 3.1 Тесты в `jacoco.rs` с полным отчётом (`<package>`, `<sourcefile>`, `<line>`): `mb = 4000000000` — ветки пропущены, строка записана; `mb = u32::MAX, cb = 1` — без паники в debug; несколько отчётов подряд выше бюджета — ошибка. Проверка: `cargo test -p ide-coverage jacoco` → новые тесты падают.
- [x] 3.2 В `jacoco::parse_into`: `mb.checked_add(cb)`, предел `MAX_LINE_BRANCHES`, `charge(1 + mb + cb)` до цикла; тип ошибки `IdeResult`; поправить `collect`, `import`, тестовый `parse`. Проверка: `cargo test -p ide-coverage jacoco` → проходят все тесты модуля.

Точка остановки: после группы 3 ждать подтверждения.

## 4. Cobertura

- [x] 4.1 Тесты в `cobertura.rs` с `<class filename>`, `<line branch="true" condition-coverage=…>`: `0% (0/4000000000)` — ветки пропущены, строка записана; `3% (3/2)` — ветки пропущены, `has_branches` не выставлен; нормальный `50% (1/2)` читается как раньше. Проверка: `cargo test -p ide-coverage cobertura` → новые тесты падают.
- [x] 4.2 В `cobertura::parse` и `parse_into`: `covered <= total`, предел, `charge(1 + total)`, тип ошибки; поправить `collect`, `import`. Проверка: `cargo test -p ide-coverage cobertura` → проходят все тесты модуля.

Точка остановки: после группы 4 ждать подтверждения.

## 5. Регрессия и общая проверка

- [x] 5.1 Тест на корректный крупный отчёт в каждом из трёх форматов (несколько сотен тысяч записей для Go, сотни веток на строку для JaCoCo): читается целиком, ошибки нет. Проверка: `cargo test -p ide-coverage` → весь крейт проходит, существующие тесты без правок, кроме смены типов результата.
- [x] 5.2 `cargo fmt --all`, затем один раз `cargo clippy -p ide-coverage -p ide-host --all-targets -- -D warnings` и `cargo test -p ide-host coverage`. Проверка: команды завершаются без ошибок и без предупреждений.
- [x] 5.3 Проверить, что `src/bindings.ts` не изменился. Проверка: `git diff --stat src/bindings.ts` → пусто.

Точка остановки: после группы 5 — отчёт пользователю. В PR в «How it was verified» — вывод тестов из 2.1, 3.1, 4.1, которые падали до правки.

## 6. Завершение

- [x] 6.1 Deltas нет (`skip_specs: true`); убедиться, что `.openspec.yaml` не менялся и в proposal оставлены «Не меняется» и «Критерий проверки». Проверка: `openspec validate review-debug-coverage-import-unbounded-ranges` → valid.
- [x] 6.2 Перед archive в tasks.md нет `[ ]`. Проверка: `grep -n "\[ \]" openspec/changes/review-debug-coverage-import-unbounded-ranges/tasks.md` → пусто.
