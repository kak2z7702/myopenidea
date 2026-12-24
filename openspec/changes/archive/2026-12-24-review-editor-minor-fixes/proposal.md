# Clear caches держит write-лок индекса в квадратичном цикле

Остаток пакета мелких находок ревью редактора и текстового слоя (02-6). Нашли чтением кода, не воспроизводили и не измеряли.

## Проблема

### 2. Clear caches держит write-лок индекса в квадратичном цикле `IndexData::shrink` (02-6)

1. Поток индекса: удалили большую папку (например, `node_modules`, игнорируемые файлы которой индексируются по имени). `remove` кладёт каждый освободившийся слот в `free` (`crates/ide-index/src/data.rs`), допустим 100 тысяч слотов, многие в конце `files`.
2. Пользователь: команда Clear caches (`clear_caches`, `src-tauri/src/commands/perf.rs:264`) вызывает `ProjectIndex::compact`, а тот `data.write().shrink()` (`crates/ide-index/src/lib.rs:696`).
3. `shrink` (`crates/ide-index/src/data.rs:1041`): `while files.last() is None { files.pop(); free.retain(|&s| s != last) }`. Здесь расходится: на каждый пустой слот в конце делается полный проход по `free`, 100 тысяч × 100 тысяч = 10^10 итераций под write-локом.
4. Все запросы к индексу (Go to File, поиск символов, автодополнение из индекса) ждут, пока цикл не закончится.

Где именно проблема: `free.retain` внутри цикла по хвосту `files`.

## Что меняем

- Пункт 2. `shrink`: сначала снимаем все пустые слоты с конца `files`, потом один раз `free.retain(|&s| (s as usize) < files.len())`.

## Не меняется

- Пункт 2: содержимое индекса после Clear caches; `assert_consistent` проходит.

## Критерий проверки

- Пункт 2. Юнит-тест в `crates/ide-index/src/data.rs`: вставляем 100 тысяч записей, удаляем последние 50 тысяч, `shrink()` укладывается в миллисекунды, `assert_consistent` проходит. Не измеряли.

## Открытые вопросы

Нет.

## Текст для GitHub issue

Каждый блок ниже — отдельный issue.

### Issue 2

Title: "Clear caches" can hold the index write lock for a quadratic loop in `IndexData::shrink`

#### Summary

`IndexData::shrink` runs `free.retain` once per trailing empty slot, which is O(trailing empty slots × free list) while holding the index write lock. Found by code review; complexity derived from code, not measured.

#### Mechanism

1. Index thread: a large folder (e.g. `node_modules`, whose ignored files are indexed by name) is deleted; `remove` pushes every freed slot onto `free` (`crates/ide-index/src/data.rs:925-929`), e.g. 100k slots, many at the end of `files`.
2. User: Clear caches (`src-tauri/src/commands/perf.rs:255-268`) calls `ProjectIndex::compact` → `data.write().shrink()` (`crates/ide-index/src/lib.rs:612-613`).
3. `shrink` (`crates/ide-index/src/data.rs:999-1004`): `while files.last() is None { files.pop(); free.retain(|&s| s != last) }`, one full pass over `free` per trailing empty slot: 100k × 100k = 10^10 iterations under the write lock.
4. Every index query (Go to File, symbol search, index-fed completion) blocks until it finishes.

#### Expected vs actual

- Expected: `shrink` is linear in the number of slots.
- Actual (by code reading): quadratic in the number of trailing empty slots.

#### Proposed fix

Pop all trailing `None`s first, then run `free.retain(|&s| (s as usize) < files.len())` once.

#### How to verify

Unit test in `data.rs`: insert 100k entries, remove the last 50k, time `shrink()` (should be milliseconds) and run `assert_consistent`. Not measured yet.

## Снято при сверке 2026-12-22

Сверяли с upstream/main 87f5a2882 чтением кода, ничего не запускали. Номера оставшихся пунктов прежние.

- Пункт 1 (порядок локов): исправлен в #11459 (b8bb8e7b8), тест `has_unsaved_changes_locks_slots_after_releasing_the_registry`.
- Пункт 3 (эхо сохранения): исправлен по существу в #10783 (84bbc87c8). `check_disk_bytes` сравнивает байты до взятия локов, под локом сравнение повторяется, только если буфер успел измениться. Само чтение файла осталось, но никого не блокирует.
- Пункт 4 (`redetect_languages`): не стоит делать. Копия текста открытых документов на изменение `package.json`, событие редкое.
- Пункт 5 (записи архива в hex viewer): не стоит делать. Нужен большой бинарный файл внутри архива, открытый и пролистанный в hex viewer.

## Решение

- Живой, польза низкая: нужно удалить десятки тысяч файлов с конца индекса и потом нажать Clear caches. Правка в одну функцию, риск низкий. P3, S.

## Итог

Дата: 2026-12-24. Код читали на upstream/main 0fa5739f7, ничего не собирали и не запускали.

Вердикт: пункты 1 и 3 исправлены раньше, пункт 2 не делаем.

Причина: чтобы заметить пункт 2, надо удалить десятки тысяч файлов с конца индекса и потом нажать Clear caches. Данные не теряются.

Что осталось реальным, но не стоит PR:

- Пункт 2: квадратичный цикл в `IndexData::shrink`.
