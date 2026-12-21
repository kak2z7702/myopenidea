# Сверка поддеревьев индекса стоит O(файлов в индексе × изменённых папок) на потоке индекса

Тип — производительность. Находка статического ревью снимка `main` (02-5), severity medium. Сложность мы вывели из кода, время не измеряли.

## Проблема

Пример: в индексе 160 тысяч файлов, `git checkout` меняет файлы в 2 000 папках, которые индекс уже знает.

1. Поток индекса, `process`: для каждого изменённого пути его папка попадает в `pending_dirs` (`crates/ide-index/src/worker.rs:1190-1199`). Получается 2 000 записей.
2. Поток индекса, через `SNAPSHOT_DELAY` (2 с, `crates/ide-index/src/worker.rs:43`): `save_snapshot_now` вызывает `reconcile(dirs)` (`:979-1024`). Первый проход в `reconcile` уже сделан через предков пути, это O(файлов × глубина), там проблемы нет (комментарий на `:985-986`). Папки, под которыми в индексе есть файлы, идут в `shallow`, неизвестные и пропавшие подпапки — в `trees`. В нашем примере почти все 2 000 папок оказываются в `shallow`.
3. `scan(Some(&trees), &shallow, ..)` считает `stale` под `data.read()` (`crates/ide-index/src/worker.rs:643-657`). Для каждого пути в индексе выполняется `dirs.iter().any(|dir| p.starts_with(dir))` по `trees` и `shallow.iter().any(|dir| dir == parent)` по `shallow`. Здесь расходится: это 160 000 × ~2 000 = около 320 миллионов сравнений `Path` по компонентам.
4. Поток индекса занят, пока не закончит этот фильтр, и не применяет следующую пачку watcher'а. По нашей оценке это секунды, но мы не измеряли. Go to File, Search Everywhere и автодополнение по символам всё это время отдают устаревшие результаты. Если в очереди стоит писатель (`compact`), последующие читатели `data` ждут.

Где именно проблема: фильтр `stale` в `scan` линейно перебирает `trees` и `shallow` для каждого пути индекса, хотя `reconcile` и `remove_trees` (`crates/ide-index/src/data.rs:949-962`) уже ищут по `HashSet` через предков.

## Что меняем

- Складываем `trees` и `shallow` в `HashSet<&Path>`. Для каждого пути индекса сверяем `p.parent()` с `shallow` и проходим `p.ancestors()` по `trees`. Итого O(файлов × глубина), как в `reconcile`.
- Для одного элемента в `trees` можно оставить `starts_with`, как делает `remove_trees`.

## Не меняется

- Набор файлов, признанных устаревшими: он должен совпасть до и после.
- Логика `reconcile`: какие папки обходятся целиком, какие на один уровень.
- Задержка `SNAPSHOT_DELAY` и порядок обработки пачек.

## Критерий проверки

- Тест по образцу `removed_subtree_costs_one_key_scan_per_batch` (`crates/ide-index/src/worker.rs:1567`): сверка 2 000 папок на 50 тысячах синтетических записей, время до и после, одинаковый набор `stale`. Либо criterion-бенчмарк рядом с `crates/ide-index/benches/index.rs`. Не измеряли.
- `cargo nextest run -p ide-index` зелёный.

## Открытые вопросы

- Реальное время на большом проекте не измеряли, «секунды» — оценка.
- Сколько папок в `pending_dirs` даёт типичный `git checkout` в больших репо, мы не смотрели.

## Текст для GitHub issue

Title: Index subtree reconcile is O(indexed files × reported folders) on the index thread

### Summary

After a watcher burst, `reconcile` was rewritten to avoid matching every indexed path against every reported folder, but the `stale` filter in `scan` still does exactly that. On a large project after a `git checkout` touching thousands of folders this keeps the index thread busy and delays the next batches. Found by code review; complexity derived from code, timing not measured.

### Mechanism

160k indexed files, `git checkout` touching files in 2,000 already indexed folders:

1. Index thread, `process`: the parent folder of every changed path goes into `pending_dirs` (`crates/ide-index/src/worker.rs:1190-1199`), 2,000 entries.
2. After `SNAPSHOT_DELAY` (`crates/ide-index/src/worker.rs:43`), `save_snapshot_now` calls `reconcile(dirs)` (`:979-1024`). Its own pass is ancestor-based, O(files × depth) (comment at `:985-986`). Known folders go to `shallow`, unknown or vanished subfolders to `trees`; here almost all 2,000 end up in `shallow`.
3. `scan(Some(&trees), &shallow, ..)` computes `stale` under `data.read()` (`crates/ide-index/src/worker.rs:643-657`): for each indexed path it runs `dirs.iter().any(|dir| p.starts_with(dir))` over `trees` and `shallow.iter().any(|dir| dir == parent)` over `shallow`. That is about 160,000 × 2,000 = 320M component-wise `Path` comparisons.
4. The index thread cannot apply the next watcher batch until this finishes (estimated seconds, not measured). Go to File, Search Everywhere and index-fed completion return stale results meanwhile; a queued writer (`compact`) makes later readers wait.

### Expected vs actual

- Expected: reconciling N reported folders costs O(indexed files × path depth), like `reconcile` and `remove_trees` (`crates/ide-index/src/data.rs:949-962`).
- Actual (by code reading): O(indexed files × (|trees| + |shallow|)).

### Proposed fix

Put `trees` and `shallow` into `HashSet<&Path>`; for each indexed path check `p.parent()` against `shallow` and walk `p.ancestors()` against `trees`. Keep `starts_with` for the single-folder case, as `remove_trees` does.

### How to verify

A test like `removed_subtree_costs_one_key_scan_per_batch` (`crates/ide-index/src/worker.rs:1567`) that reconciles 2,000 reported folders over 50k synthetic entries, timed before/after, or a criterion bench next to `crates/ide-index/benches/index.rs`. The stale set must be identical. Not measured yet.

## Решение

- Решение: берём
- Приоритет: P1, сложность S
- Что поправить в proposal перед apply: нет. При реализации использовать HashSet и сохранить семантику dirs=None, пустого списка и одиночного дерева.
- Порядок и зависимости: независим, можно параллельно с остальными. Общих файлов с другими change'ами нет (ide-index/src/worker.rs, benches/index.rs). Идёт в одной очереди с пунктом 02-6 из review-editor-minor-fixes, они параллельны (разные функции индекса).
- Не проверено: реальные задержки; оценка 320 млн сравнений — верхняя, не измеряли.
