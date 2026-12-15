# Не держать реестр документов, пока ждём блокировку документа

Тип — стабильность. Находка статического ревью (02-4); код main перечитали, ничего не собирали и не запускали, взаимную блокировку не воспроизводили.

## Проблема

В `crates/ide-workspace/src/documents.rs` два места берут блокировки реестра (`registry`) и слота документа в разном порядке.

1. Поток A (команда сохранения) вызывает `save_as` для безымянного документа. `with_doc` берёт `operations`, затем слот документа `S` (`documents.rs:600-607`) и внутри замыкания пишет файл на диск (`write_to`, с fsync).
2. Поток B вызывает `has_unsaved_changes` (`documents.rs:1378-1380`). Он берёт `registry` и, не отпуская его, перебирает записи и берёт `entry.slot.lock()` у каждой. `operations` он не берёт. На слоте `S` поток B ждёт, пока A закончит запись.
3. Поток A дописал файл и берёт `registry.lock()`, чтобы перенести документ на новый ключ (`documents.rs:1290`).
4. Здесь расходится: A держит `S` и ждёт `registry`, B держит `registry` и ждёт `S`. Блокировка вечная.
5. Дальше любая операция проекта, которой нужен `slot()` (он берёт `registry`, `documents.rs:590-597`), зависает.

Тот же порядок «реестр, потом слот» у `release_client_refs` (`documents.rs:961`), но он сначала берёт `operations`, которую держит и `save_as`, поэтому там цикла нет. Остальные места, где слот берётся под `registry` или `registry` под слотом, не перебирали.

Вызывающие `has_unsaved_changes`: проверка простоя демона (`crates/ide-host/src/daemon.rs:631-640`, в асинхронном цикле, то есть блокируется и поток Tokio) и закрытие проекта (`crates/ide-host/src/lib.rs:484`). Без `save_as` метод тоже держит реестр, пока ждёт слот, занятый долгим сохранением, и тормозит все операции проекта.

Достижимость по разбору Codex: демон вызывает проверку только когда нет клиентов, а закрытие с мобильного ждёт закрытия окон, поэтому одновременное попадание редкое. Не воспроизводили.

Где именно проблема: `has_unsaved_changes` берёт слот под удерживаемым реестром, а `save_as` берёт реестр под удерживаемым слотом.

## Что меняем

- В `has_unsaved_changes` сначала собираем клоны слотов под `registry`, отпускаем реестр, и только потом берём слоты по одному. Так уже сделано в `sync_open_documents` (`documents.rs:1837-1839`).
- Нужен ли `try_lock` (демону достаточно подсказки) — решаем при взятии в работу. Пока не добавляем.

## Не меняется

- Порядок блокировок в `save_as` и в `with_doc`.
- Результат `has_unsaved_changes` для документа без одновременных операций.
- Публичные сигнатуры.

## Критерий проверки

- Тест с двумя потоками и барьером: один находится внутри `save_as` после взятия слота, другой вызывает `has_unsaved_changes`; оба завершаются за таймаут. Для этого нужна точка останова перед `registry.lock()` в `save_as` (`documents.rs:1290`); как её сделать без хука в продакшн-коде, не решали. Не гоняли.
- Весь `cargo test -p ide-workspace`, потому что трогаем общий файл.

## Открытые вопросы

- Если слот документа удаляется из реестра между сбором клонов и проверкой, закрытый документ (`st.closed`) считать несохранённым или нет? Сейчас закрытый документ в реестре тоже вернул бы `dirty`; поведение нужно сохранить.
- Есть ли другие пары «слот, потом реестр» в файле (`documents.rs:727`, `820`, `891`, `919`, `932` берут реестр; вложенность в `with_doc` не проверяли).

## Решение

- Решение: берём отдельным change, как посоветовал Codex.
- Приоритет: P1, сложность S. Подтверждён цикл ожидания между `save_as:1282-1290` и `has_unsaved_changes:1378`; не P0, потому что достижимость редкая.
- Зависимости: общий `documents.rs` с `review-editor-minor-fixes`, `search-registry-lock` и 02-8; по разбору Codex порядок последовательный, 02-4 первым. Пункт 02-4 из `review-editor-minor-fixes` переносится сюда.
- Не проверено: воспроизведение блокировки, полный список мест с обратным порядком.

## Текст для GitHub issue

Title: Possible deadlock between `has_unsaved_changes` and `save_as` (registry and document slot locked in opposite order)

**Summary**

`Documents::has_unsaved_changes` holds the registry lock while waiting for document slots; `Documents::save_as` holds a slot and then takes the registry lock. Two threads doing these at once can deadlock, after which every document operation of the project hangs. Found by code reading; not reproduced.

**Mechanism**

1. Thread A: `save_as` of an untitled document goes through `with_doc`, which locks `operations` and then the slot `S` (`crates/ide-workspace/src/documents.rs:600-607`), and writes the file with fsync (`documents.rs:1282-1290`).
2. Thread B: `has_unsaved_changes` locks `registry` and then each `entry.slot.lock()` (`documents.rs:1378-1380`); it does not take `operations`. It blocks on `S` holding `registry`.
3. Thread A finishes the write and calls `self.registry.lock()` to re-key the document (`documents.rs:1290`). A holds `S` and waits for `registry`; B holds `registry` and waits for `S`.
4. Every later call that needs `slot()` (`documents.rs:590-597`) waits for `registry` forever. Callers of B: the daemon idle check (`crates/ide-host/src/daemon.rs:631-640`, on an async worker) and project close (`crates/ide-host/src/lib.rs:484`).

**Expected vs actual**

- Expected: a consistent lock order, or no slot lock under the registry lock.
- Actual: opposite order in the two methods. Even without `save_as`, `has_unsaved_changes` stalls the registry while a slot is busy saving.

**Proposed fix**

Collect the slot clones under the registry lock, release it, then lock each slot, as `sync_open_documents` does (`documents.rs:1837-1839`).

**How to verify**

- A two-thread test with a barrier: one thread inside `save_as` after locking the slot, the other calling `has_unsaved_changes`; both finish within a timeout. This needs a pause point before `registry.lock()` at `documents.rs:1290`.
- `cargo test -p ide-workspace`.
