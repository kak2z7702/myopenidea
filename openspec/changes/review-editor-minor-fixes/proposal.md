# Мелкие находки ревью редактора и текстового слоя

Тип — пакет мелких исправлений: один баг с порядком локов и четыре места с лишней работой. Находки статического ревью снимка `main` (02-4, 02-6, 02-7, 02-8, 02-9), у всех severity low. Ничего не собирали, не запускали и не измеряли. Каждый пункт можно отправить отдельным issue и чинить отдельным PR.

## Проблема

### 1. Обратный порядок локов реестра и слота документа: `has_unsaved_changes` против `save_as` (02-4)

1. Поток A: `save_as` для untitled-документа берёт `operations`, затем `with_doc` берёт слот документа `S` и пишет файл с fsync (`crates/ide-workspace/src/documents.rs:1266-1286`).
2. Поток B: `has_unsaved_changes()` берёт `registry` и, не взяв `operations`, по очереди лочит слоты (`crates/ide-workspace/src/documents.rs:1378-1380`). Доходит до `S` и ждёт, держа `registry`.
3. Поток A: запись закончилась, вызываем `self.registry.lock()` для перекладки ключей (`crates/ide-workspace/src/documents.rs:1290`). Здесь расходится: A держит `S` и ждёт `registry`, B держит `registry` и ждёт `S`. Взаимная блокировка.
4. С этого момента зависает любая операция над документами проекта, потому что `slot()` берёт `registry`.

Кто вызывает `has_unsaved_changes`: проверка простоя демона `has_live_work` (`crates/ide-host/src/daemon.rs:631-640`, вызывается из async-цикла на `:557`, то есть блокирует воркер Tokio) и `crates/ide-host/src/lib.rs:484`. `release_client_refs` берёт локи в том же порядке registry, потом слот, но сначала берёт `operations`, как и `save_as`, поэтому он безопасен. Даже без `save_as` `has_unsaved_changes` держит реестр, пока ждёт слот, занятый сохранением, и этим останавливает все операции с документами.

Где именно проблема: `has_unsaved_changes` лочит слоты под `registry` и без `operations`. Гонку не воспроизводили.

### 2. Clear caches держит write-лок индекса в квадратичном цикле `IndexData::shrink` (02-6)

1. Поток индекса: удалили большую папку (например, `node_modules`, игнорируемые файлы которой индексируются по имени). `remove` кладёт каждый освободившийся слот в `free` (`crates/ide-index/src/data.rs:925-929`), допустим 100 тысяч слотов, многие в конце `files`.
2. Пользователь: команда Clear caches (`src-tauri/src/commands/perf.rs:255-268`) вызывает `ProjectIndex::compact`, а тот `data.write().shrink()` (`crates/ide-index/src/lib.rs:612-613`).
3. `shrink` (`crates/ide-index/src/data.rs:999-1004`): `while files.last() is None { files.pop(); free.retain(|&s| s != last) }`. Здесь расходится: на каждый пустой слот в конце делается полный проход по `free`, 100 тысяч × 100 тысяч = 10^10 итераций под write-локом.
4. Все запросы к индексу (Go to File, поиск символов, автодополнение из индекса) ждут, пока цикл не закончится.

Где именно проблема: `free.retain` внутри цикла по хвосту `files`.

### 3. Каждое сохранение открытого файла перекодирует весь буфер и читает весь файл, когда приходит эхо watcher'а (02-7)

1. Блокирующий поток: `save` пишет файл и запоминает `disk_mtime` и `disk_len` (`st.synced`, `crates/ide-workspace/src/documents.rs:1230`).
2. Поток watcher'а: ОС сообщает, что файл изменился. `on_disk_changed` (`crates/ide-host/src/project.rs:859`) вызывает `reload_from_disk(dedup = false)` (`crates/ide-workspace/src/documents.rs:1854-1859`).
3. Под `with_doc`, то есть под общим `operations` (см. `review-editor-save-blocks-all-edits`): отметка совпадает, документ чистый и не native-to-ascii. Условие на `:1880-1889` вычисляет `ide_vfs::encode(&st.doc.text_for_save(), ..)` (полная копия текста и полное кодирование) и `std::fs::read(&st.path)` (полное чтение) и сравнивает. Здесь расходится: для нашего собственного сохранения они равны, ничего не происходит, но мы уже сделали две аллокации размером с файл и прочитали его целиком.

Комментарий в коде объясняет, зачем сравнивать байты: внешняя запись может сохранить и mtime, и длину. Но цена растёт с размером файла и платится на каждое сохранение, под локом.

Где именно проблема: проверка эха сравнивает полные байты вместо отпечатка того, что мы записали.

### 4. Повторное определение языка копирует полный текст каждого открытого документа ради первой строки (02-8)

1. Поток watcher'а: изменился `package.json` (правка или `npm install`), `is_content_marker` срабатывает, вызывается `redetect_languages()` (`crates/ide-host/src/project.rs:872-876`).
2. Под общим `operations`, для каждого открытого документа: `st.doc.text()` собирает весь rope в `String` только чтобы взять `text.lines().next()` для определения по hashbang (`crates/ide-workspace/src/documents.rs:1494-1504`). Здесь расходится: при нескольких больших открытых файлах это десятки МиБ копирования на каждое изменение `package.json`, а полный текст нужен только если язык действительно поменялся (чтобы переоткрыть документ для observer'ов).

То же в `save_as` (`crates/ide-workspace/src/documents.rs:1311-1313`), но там это один документ и разовое действие.

Где именно проблема: полный текст строится до проверки, изменился ли язык.

### 5. Hex viewer и probe распаковывают запись архива целиком на каждый вызов (02-9)

Пример: бинарная запись на 200 MiB внутри jar, zip или tar.gz, открытая из дерева проекта.

1. UI: `fs_probe` вызывает `probe` (`crates/ide-vfs/src/bytes.rs:50-55`). Комментарий у функции обещает читать только начало, но для пути внутри архива она читает запись целиком через `read_archive_entry`, если запись не больше `MAX_OPEN_SIZE` (512 MiB). Всё ради проверки первых 8 KiB на нулевые байты. Файлы больше 50 MiB дальше открываются в hex viewer (`src/features/viewers/fileKinds.ts:87`).
2. UI: каждая страница hex viewer'а вызывает `fs_read_range(offset, len ≤ 1 MiB)`, это `read_range`, затем `archive_bytes` (`crates/ide-vfs/src/bytes.rs:39-47`, `:67-73`), затем `read_archive_entry` (`crates/ide-vfs/src/archive.rs:287-320`). Здесь расходится: запись снова распаковывается целиком, и от неё отрезается 1 MiB. Прокрутка стоит O(размер записи) на страницу, квадратично в сумме. Для `.tar.gz` распаковка ещё и начинается с начала архива. Каждый вызов держит мьютекс архива, и другие чтения из того же архива (например, исходники библиотек) ждут.

Где именно проблема: `probe` и `read_range` для записей архива не стримят, а читают запись целиком.

## Что меняем

1. `has_unsaved_changes`: под локом реестра собираем слоты, отпускаем реестр и только потом лочим слоты, как уже делает `sync_open_documents` (`crates/ide-workspace/src/documents.rs:1838-1847`). Демону нужна только подсказка, поэтому можно взять `try_lock` и считать занятый слот «возможно грязным».
2. `shrink`: сначала снимаем все пустые слоты с конца `files`, потом один раз `free.retain(|&s| (s as usize) < files.len())`.
3. Запоминаем хеш (например, blake3) байтов, которые записал `write`. При совпадении отметки хешируем файл потоковым чтением и сравниваем с ним, буфер не перекодируем.
4. `redetect_languages` и `save_as`: первую строку берём из rope (`st.doc.line(0)`, есть в `crates/ide-text/src/lib.rs:294`), полный текст строим только внутри ветки `language != st.language && st.observed`.
5. `probe` для записи архива читает из ридера записи не больше `SNIFF_LEN` байт. `read_range` пропускает `offset` байт через `io::copy` в `io::sink()` и читает `len`; для сжатых данных это всё ещё O(offset), но без аллокации на всю запись. Либо кэшируем последнюю распакованную запись по (отметка архива, запись).

## Не меняется

- Пункт 1: что считается несохранёнными изменениями и когда демон гаснет по простою.
- Пункт 2: содержимое индекса после Clear caches; `assert_consistent` проходит.
- Пункт 3: внешняя запись с тем же mtime и длиной по-прежнему распознаётся и перечитывается.
- Пункт 4: результат определения языка и UI-режима, уведомления observer'ов при смене языка.
- Пункт 5: что показывает hex viewer и как probe классифицирует файл.

## Критерий проверки

1. Тест с двумя потоками и барьером: один внутри `save_as` после того, как слот взят (нужна тестовая точка перед `registry.lock()` на `crates/ide-workspace/src/documents.rs:1290`, observer `saved` не подходит), второй вызывает `has_unsaved_changes`. Оба должны завершиться за таймаут. Не писали и не запускали.
2. Юнит-тест в `crates/ide-index/src/data.rs`: вставляем 100 тысяч записей, удаляем последние 50 тысяч, `shrink()` укладывается в миллисекунды, `assert_consistent` проходит. Не измеряли.
3. Считаем вызовы `encode` или время `on_disk_changed` после сохранения документа на 20 MiB, до и после. Тест, что внешняя запись с тем же mtime и длиной всё ещё подхватывается. Не измеряли.
4. Тест: `redetect_languages` с одним открытым документом на 50 MiB без смены языка не строит полный текст (счётчик или замер). Не измеряли.
5. Тест: `probe` на большой записи zip читает не больше `SNIFF_LEN` байт (оборачиваем ридер и считаем). Замер `read_range` по последовательным страницам до и после. Не измеряли.

## Открытые вопросы

- Пункт 1 — взаимная блокировка, она полностью вешает документы проекта. Severity low ревьюер поставил из-за редкого сочетания (`save_as` untitled-буфера одновременно с проверкой демона или `lib.rs:484`). Может, стоит поднять до medium; решайте сами.
- Пункт 3: хеш или окно времени после своей записи? Хеш надёжнее, окно проще. Мы за хеш.
- Пункт 5: стриминг или кэш последней записи? Для `.tar.gz` стриминг всё равно распаковывает с начала, кэш даёт O(1) на страницу, но держит до 512 MiB памяти. Не решили.

## Текст для GitHub issue

Каждый блок ниже — отдельный issue.

### Issue 1

Title: Lock-order inversion between the document registry and a document slot (`has_unsaved_changes` vs `save_as`)

#### Summary

`Documents::has_unsaved_changes` locks the registry and then each document slot without taking `operations`; `save_as` locks a slot and then the registry. Run together, they can deadlock and hang every document operation of the project. Found by code review; not reproduced.

#### Mechanism

1. Thread A: `save_as` on an untitled document takes `operations`, then `with_doc` locks the document's slot `S` and writes the file with fsync (`crates/ide-workspace/src/documents.rs:1266-1286`).
2. Thread B: `has_unsaved_changes()` locks `registry` and iterates the slots calling `slot.lock()` (`crates/ide-workspace/src/documents.rs:1378-1380`); it blocks on `S` while holding `registry`.
3. Thread A: after the write it calls `self.registry.lock()` to re-key the document (`crates/ide-workspace/src/documents.rs:1290`). A holds `S` and waits for `registry`; B holds `registry` and waits for `S`.
4. Every later document operation hangs (`slot()` needs `registry`).

Callers: the daemon idle check `has_live_work` (`crates/ide-host/src/daemon.rs:631-640`, called from the async loop at `:557`, so it also blocks a Tokio worker) and `crates/ide-host/src/lib.rs:484`. `release_client_refs` uses the same registry-then-slot order but takes `operations` first, as `save_as` does, so it is safe. Even without `save_as`, `has_unsaved_changes` holding the registry while waiting for a slot that is busy saving stalls all document operations.

#### Expected vs actual

- Expected: checking for unsaved changes never blocks or deadlocks document operations.
- Actual (by code reading): a possible deadlock with `save_as`, and a stall behind any slow save.

#### Proposed fix

Collect the slots under the registry lock, release it, then lock each slot (as `sync_open_documents` does at `crates/ide-workspace/src/documents.rs:1838-1847`), or take `operations` first. The daemon only needs a hint, so `try_lock` (treating a busy slot as possibly dirty) is also fine.

#### How to verify

A two-thread test with a barrier: one thread inside `save_as` after the slot is locked (needs a test hook before `registry.lock()` at line 1290; an observer `saved` callback is not enough), the other calling `has_unsaved_changes`; assert both finish within a timeout. Not written or run yet.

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

### Issue 3

Title: Every save of an open file re-encodes the whole buffer and reads the whole file back when the watcher echoes it

#### Summary

When the OS reports our own save, `reload_from_disk` re-checks a clean document whose stamp matches by encoding the whole buffer and reading the whole file. For our own write they are always equal, so the work is wasted, and it runs under the document lock. Found by code review; cost not measured.

#### Mechanism

1. Blocking thread: `save` writes the file and records `disk_mtime` / `disk_len` (`crates/ide-workspace/src/documents.rs:1230`).
2. Watcher thread: the OS reports the file as modified; `on_disk_changed` (`crates/ide-host/src/project.rs:859`) calls `reload_from_disk(dedup = false)` (`crates/ide-workspace/src/documents.rs:1854-1859`).
3. Under `with_doc`: the stamp matches, the document is clean and not native-to-ascii, so the condition at `crates/ide-workspace/src/documents.rs:1880-1889` evaluates `ide_vfs::encode(&st.doc.text_for_save(), ..)` (full copy and encode) and `std::fs::read(&st.path)` (full read) and compares them. For our own save they are equal and nothing happens, after two file-sized allocations and a full read.

The code comment explains why bytes are compared (an external write may keep both mtime and length); the cost is the problem, not the check.

#### Expected vs actual

- Expected: the echo of our own save is recognized cheaply.
- Actual (by code reading): cost proportional to file size on every save, under the document lock.

#### Proposed fix

Remember a hash (e.g. blake3) of the bytes `write` produced; on a matching stamp, hash the file in a streaming read and compare with it, without re-encoding the buffer. Alternative: skip the byte check when the echo arrives shortly after our own write with the same stamp.

#### How to verify

Count `encode` calls or time `on_disk_changed` after saving a 20 MiB document, before/after; keep a test that an external write with the same mtime and length is still picked up. Not measured yet.

### Issue 4

Title: Language re-detection copies the full text of every open document to read its first line

#### Summary

`Documents::redetect_languages` materializes each open document's whole text just to read the first line for hashbang detection. It runs on every edit of a content marker such as `package.json`. Found by code review; not measured.

#### Mechanism

1. Watcher thread: `package.json` changes (an edit or `npm install`), `is_content_marker` matches and `redetect_languages()` runs (`crates/ide-host/src/project.rs:872-876`).
2. Under the project-wide `operations` lock, for every open document: `st.doc.text()` builds a `String` of the whole rope only to take `text.lines().next()` (`crates/ide-workspace/src/documents.rs:1494-1504`). The full text is only needed when the language actually changed (to reopen the document for observers).

`save_as` does the same for one document (`crates/ide-workspace/src/documents.rs:1311-1313`).

#### Expected vs actual

- Expected: re-detection reads only the first line unless the language changes.
- Actual (by code reading): a full copy of every open document per content-marker change.

#### Proposed fix

Use the rope's first line (`st.doc.line(0)`, `crates/ide-text/src/lib.rs:294`) for detection and build the full text only inside the `language != st.language && st.observed` branch. Same in `save_as`.

#### How to verify

Unit test that `redetect_languages` with one 50 MiB open document and no language change does not build the full text (a counter or a timing assertion). Not measured yet.

### Issue 5

Title: Hex viewer and probe decompress a whole archive entry on every call

#### Summary

For paths inside archives, `probe` reads the whole entry to sniff 8 KiB, and `read_range` decompresses the whole entry for every hex-viewer page. Scrolling a large entry is quadratic overall and holds the archive mutex. Found by code review; not measured.

#### Mechanism

A 200 MiB binary entry inside a jar/zip/tar.gz opened from the project tree:

1. UI: `fs_probe` → `probe` (`crates/ide-vfs/src/bytes.rs:50-55`). Its doc says it "reads only the head", but for archive paths up to `MAX_OPEN_SIZE` (512 MiB) it calls `read_archive_entry` and reads the whole entry to check the first 8 KiB for NUL bytes. Files over 50 MiB then open in the hex viewer (`src/features/viewers/fileKinds.ts:87`).
2. UI: each hex page → `fs_read_range(offset, len ≤ 1 MiB)` → `read_range` → `archive_bytes` (`crates/ide-vfs/src/bytes.rs:39-47`, `:67-73`) → `read_archive_entry` (`crates/ide-vfs/src/archive.rs:287-320`) decompresses the whole entry again (for `.tar.gz` from the start of the archive) and slices 1 MiB. Each call holds the archive's mutex, blocking other reads from the same archive (e.g. library sources).

#### Expected vs actual

- Expected: probing reads at most the sniff length; reading a page costs about one page.
- Actual (by code reading): O(entry size) per call.

#### Proposed fix

Stream the entry: for `probe`, read at most `SNIFF_LEN` bytes from the zip/tar entry reader; for `read_range`, skip `offset` bytes with `io::copy` into `io::sink()` and read `len` bytes (still O(offset) for compressed data, but no full-entry allocation), or cache the last decompressed entry by (archive stamp, entry).

#### How to verify

A test that `probe` on a large zip entry reads at most `SNIFF_LEN` bytes (wrap the reader and count), and timing of `read_range` over consecutive pages before/after. Not measured yet.

## Решение

- Решение: берём с поправкой. При apply разбить на отдельные PR по пунктам.
- Приоритет: P1, сложность M суммарно
- Что поправить в proposal перед apply: пункт 02-4 выделить в отдельный change и делать первым; в пункте 02-8 пример с package.json не подтверждён (is_content_marker требует маркер с `::`), убрать его; в 02-9 не кэшировать безусловно до 512 МиБ.
- Порядок и зависимости: общий файл documents.rs. Очередь 1: 02-4, потом review-editor-search-registry-lock, потом 02-8. Очередь 2: 02-7, потом review-editor-save-blocks-all-edits. 02-6 параллельно с review-editor-index-reconcile-quadratic (ide-index/src/data.rs). 02-9 (ide-vfs/src/{archive,bytes}.rs) параллельно с остальными. Пересечение с review-core-close-window-edit-lock: оба берут `operations`, закрытие окна лучше сделать до переработки Documents.
- Не проверено: реальная достижимость взаимной блокировки в 02-4 (не воспроизведена), задержки и память.

Пункты:

- 02-4, registry и slot: берём отдельным change (выделить немедленно). Приоритет P1, S. Подтверждён цикл ожидания между save_as (documents.rs:1286-1290) и has_unsaved_changes (:1379). Фикс: сначала собрать ссылки на слоты, отпустить реестр, затем проверять их. try_lock с трактовкой занятого слота как грязного не брать для общего has_unsaved_changes, он участвует в отказе закрытия retained-проекта. Это P1, не P0: на практике достижимость редкая.
- 02-6, shrink: берём. P2, S. retain внутри цикла (data.rs:999-1004) заменить одним проходом после усечения.
- 02-7, эхо сохранения: берём с поправкой. P2, M. Хеш сохранённых байтов, потоковое сравнение, корректная инвалидация. Временное окно игнорирования не использовать. Риск средний.
- 02-8, определение языка: берём. P2, S. Использовать line(0), сохранить семантику пустого текста.
- 02-9, архивы: берём с поправкой. P2, M. Потоковое чтение ограниченного диапазона и заголовка, без безусловного кэша до 512 МиБ. Для gzip остаётся стоимость прохода до позиции записи.
