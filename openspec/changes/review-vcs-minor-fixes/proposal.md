# ide-vcs: мелкие исправления по ревью

Находки статического ревью `crates/ide-vcs`, severity low. Каждый пункт можно брать отдельным PR. Ничего из этого мы не запускали и не измеряли; везде, где написано «подтверждено», имеем в виду, что путь кода прочитан.

## Проблема

Пункты ниже независимы. У каждого своя цепочка шагов, свой мини-блок для issue и своя оценка.

### 1. Compare читает файл целиком до проверки размера (13v-3)

1. Файл есть в ревизии как удалённый, а сейчас появился как неотслеживаемый.
2. `compare.rs:257-266` вызывает `blob_at` (весь старый blob) и `std::fs::read(path)` (весь новый файл).
3. Проблемный шаг. Только после этого сравнивается `old.len().max(new.len()) <= 10 MiB`. Соседняя ветка для обычных неотслеживаемых файлов (`compare.rs:~284`) сначала смотрит `metadata().len()`.

Где именно проблема: проверка лимита стоит после чтения; файл в 2 ГБ грузится целиком, чтобы его отбросить.

### 2. Фиксированное имя временного индекса при частичном коммите (13v-7)

1. `commit_selected` (`write.rs:~998`) всегда берёт `<git_dir>/openidea-partial-index`.
2. Остальные временные индексы в крейте (`cli::TempIndex`, `pending_changes`) имеют pid и счётчик в имени.
3. Проблемный шаг. Два коммита одновременно на одном git-каталоге (второе окно IDE на том же проекте, окно Commit и действие плагина или агента) делят файл: `File::create` усекает индекс другого коммита, а `Drop` (`write.rs:~974`) первого завершившегося удаляет файл у второго.
4. Результат по чтению кода: ошибка коммита или коммит с неверным деревом.

Где именно проблема: общее имя временного файла у параллельных коммитов. Подтверждено не полностью: предположение, что второй коммит возможен одновременно, не проверяли.

### 3. Импорт patch в полку не атомарен и гоняется за id (13v-8)

1. `import_patch` (`shelf.rs:~978-1004`) выбирает id циклом `while shelf.join(&id).exists()`, потом `create_dir`.
2. Проблемный шаг. Два импорта (или импорт и автоматическая полка с тем же slug) могут выбрать один id; второй `create_dir` вернёт AlreadyExists, пользователь увидит сырую ошибку ОС.
3. `PATCH` пишется `std::fs::write` сразу под итоговым именем, `INFO` после. `list()` и `entry_dir()` считают наличие `PATCH` признаком записи. Сбой между записями оставляет обрезанный patch в списке как валидную полку, а очистки при ошибке нет.
4. `write_entry` (`shelf.rs:741-780`) делает всё правильно: цикл `create_dir`, tempfile и `persist`, очистка при ошибке.

Где именно проблема: `import_patch` дублирует создание записи без атомарности, которая есть в `write_entry`.

### 4. Shelve откатывает файлы до того, как полка надёжно сохранена (13v-9)

1. `shelve` (`shelf.rs:~592-600`) сохраняет patch через `NamedTempFile::persist` без `sync_all` и сразу делает `revert_files` (`git restore --source=HEAD --worktree` и удаление новых файлов).
2. Проблемный шаг. При потере питания или падении ядра вскоре после этого файловая система может сохранить откат и потерять patch с отложенным выделением блоков: останется пустой или отсутствующий patch для изменений, которых уже нигде нет.
3. Также `shelve` не проверяет, что сохранённый patch применяется обратно (`git apply --check`), прежде чем удалить работу пользователя.

Где именно проблема: порядок «сохранили без fsync, сразу откатили». Статус: предположение, не воспроизводилось.

### 5. Gutter и diff-text без лимитов размера (13v-10)

1. `Repo::line_hunks` (`lib.rs:~1370-1400`) — дифф для gutter редактора. На каждый вызов он грузит весь blob HEAD или индекса (`blob_at`, распаковка), декодирует, нормализует окончания строк (две копии) и гоняет diff по всем строкам.
2. Проблемный шаг. Лимита размера нет, в отличие от `staged_text.rs:150-165`, который сначала смотрит размер в заголовке объекта.
3. `diff_text` (`write.rs:~479-520`) для неотслеживаемого файла зовёт `git diff --no-index`, для отслеживаемого `git diff` через `run` без лимита, потом `decode_diff` в одну String для IPC. В Restricted Mode читает файл целиком через `std::fs::read`.
4. Отслеживаемый сгенерированный файл на 30 МБ, который редактируют, повторяет это на каждый debounce.

Где именно проблема: у пути gutter и diff-text нет порога размера. Подтверждено не полностью: ограничения у вызывающих мы не читали.

### 6. Apply полки с `--3way` сбрасывает индекс чисто применённых файлов к HEAD (13v-11)

1. Обычный apply не проходит `--check`, код запускает `git apply --3way`, он стейджит применённое.
2. Чтобы «оставить индекс как был», `apply_patch` (`patch.rs:~650-656`) делает `git reset -q -- <все неконфликтные пути>`.
3. Проблемный шаг. Для пути, который пользователь раньше застейджил (целиком или частично), «как был» — это не HEAD: reset стирает прежнее staged-состояние, а новый файл из staged add превращается в неотслеживаемый. Содержимое на диске остаётся, теряется выбор staged.

Где именно проблема: `reset` к HEAD вместо восстановления индекса, каким он был до apply. Статус: поведение, возможно, задумано, но побочный эффект нигде не описан; не воспроизводили.

### 7. Защита write-back индекса сравнивает только длину и mtime (13v-12)

1. Status фиксирует индекс как (длина, mtime) до чтения и после скана пишет обновлённую копию, только если отпечаток сохранился (`index_writes.rs:7-30`, использование в `status.rs:~358` и `status.rs:~477`).
2. `git add` уже застейдженного файла (новый blob, то же число записей) даёт индекс той же длины. Если разрешение mtime грубое (HFS+, FAT/exFAT 2 с, сетевые шары; `on_network()` у нас поддерживается) и запись в том же тике, отпечаток совпадает.
3. Проблемный шаг. Write-back заменяет внешний индекс устаревшей копией из памяти и молча снимает этот add. Проверка и `write_changes` не атомарны относительно других процессов: gix берёт `index.lock`, но проверка идёт раньше.

Где именно проблема: слабый отпечаток индекса и проверка вне блокировки. Статус: предположение, не воспроизводилось.

### 8. Не-UTF-8 имена файлов портятся в CLI-варианте status (13v-13)

1. CLI status работает с `-z`, то есть байты точные, но весь вывод декодируется `String::from_utf8_lossy` (`status.rs:551` и `status.rs:568`) перед `parse_porcelain_v2`.
2. Проблемный шаг. Имя с байтами не в UTF-8 (Latin-1 из старых архивов, Linux) превращается в U+FFFD.
3. Строки несут несуществующий путь: staging, discard и открытие падают («pathspec did not match»). CLI-вариант используется как раз в сломанных репозиториях (ошибка gitoxide, Restricted Mode, флаг `cli_status`), так что файл скрыт там, где нужнее всего.

Где именно проблема: потеря байтов имени на lossy-декодировании до разбора. Статус: путь gix мы не проверяли, подтверждено только для CLI.

## Что меняем

- Пункт 1: сначала `metadata().len()`, как в ветке на `compare.rs:~284`; размер старого blob берём из заголовка объекта.
- Пункт 2: берём `cli::TempIndex::new(r)` вместо фиксированного имени; локальный `TempIndex` в `write.rs` можно удалить.
- Пункт 3: `import_patch` переиспользует `write_entry`.
- Пункт 4: `sync_all` на временном файле до `persist` и дешёвая проверка `apply --check` на временном индексе до `revert_files`.
- Пункт 5: проверяем размер по заголовку и возвращаем пустой результат выше порога (как в `staged_text.rs`); ограничиваем вывод diff.
- Пункт 6: запоминаем индекс (`write-tree` до apply) и восстанавливаем из него записи чистых путей вместо reset к HEAD.
- Пункт 7: добавляем в отпечаток контрольную сумму индекса (последние 20 или 32 байта) и перепроверяем после взятия блокировки.
- Пункт 8: разбираем записи как байты, имя не в UTF-8 показываем явной строкой «неподдерживаемое имя» или держим путь как `OsString`.

## Не меняется

- Результаты Compare, список полок и формат записи полки (`INFO`, `PATCH`).
- Состав и поведение commit/apply/status при обычных именах и обычном индексе.
- Публичные сигнатуры крейта, кроме случаев, когда пункт 8 потребует нового типа пути; тогда выносим его в отдельный change.

## Критерий проверки

- Для каждого пункта свой тест, где это возможно: 1 и 5 — файл выше порога не читается; 2 — два параллельных `commit_selected`; 3 — два параллельных импорта и сбой записи `INFO`; 6 — застейдженный файл остаётся застейдженным после unshelve; 7 — фейковый индекс той же длины и mtime; 8 — файл с именем в Latin-1 в CLI-ветке. Не писали и не запускали.
- Пункт 4 проверяется только чтением кода: потерю питания тестом не воспроизвести.
- Весь `cargo test -p ide-vcs` после изменения сигнатур.
- Замеров производительности для пунктов 1 и 5 нет, цифр до и после не приводим.

## Открытые вопросы

- Пункт 2: действительно ли два коммита могут идти параллельно на одном `git_dir`? Блокировки на уровне `Repo` мы не смотрели. Не проверяли.
- Пункт 5: какой порог для gutter и есть ли защита у вызывающих? Мы их не читали.
- Пункт 6: задуман ли сброс индекса? Спросить мейнтейнеров полок.
- Пункт 8: нужен ли пункт, если gix-ветка и так теряет имя? Не проверяли.
- Брать ли все пункты одним PR? По правилам проекта «одна проблема на PR», поэтому нарезаем на отдельные.

## Решение

- Решение: берём, режем на отдельные PR по пунктам.
- Приоритеты и сложность (наша оценка, не измерение):
  - 1: P3, S. 2: P3, S. 3: P3, S. 4: P2, M. 5: P3, M. 6: P3, M. 7: P2, M. 8: P3, M.
- Зависимости и общие файлы: пункты 3 и 4 оба в `shelf.rs`; пункты 2 и 5 оба в `write.rs`; пункт 1 в `compare.rs` рядом с review-vcs-compare-realpath-per-file; пункт 7 и пункт 8 оба в `status.rs`.

## Текст для GitHub issue

Ниже мини-блоки, по одному на пункт. Каждый можно заводить отдельным issue.

### 1. Title: Compare with Branch reads a reappeared file in full before checking its size

**Summary**: for a path deleted in the revision but present as an untracked file, `compare.rs:257-266` loads the old blob and the whole new file, then compares the lengths against the 10 MiB cap. The sibling branch for plain untracked files checks `metadata().len()` first. Found by static review; not measured.

**Mechanism**: 1. `blob_at` loads the old blob. 2. `std::fs::read` loads the new file. 3. Only then `old.len().max(new.len()) <= 10 MiB`.

**Expected vs actual**: expected, size is checked before reading; actual, a 2 GB file is loaded and discarded.

**Proposed fix**: `metadata().len()` first, and the old blob size from the object header.

**How to verify**: test with a file above the cap; the content is not read. Not run.

### 2. Title: Partial commit uses a fixed temporary index name

**Summary**: `commit_selected` (`crates/ide-vcs/src/write.rs:~998`) always uses `<git_dir>/openidea-partial-index`, unlike the other temp indexes in the crate. Suspected; not reproduced.

**Mechanism**: 1. Two commits on one git dir run at once. 2. `File::create` truncates the other commit's index while git reads it. 3. The first to finish deletes the file in `Drop` (`write.rs:~974`).

**Expected vs actual**: expected, independent temp files; actual, a failed commit or one with a wrong tree (by code reading).

**Proposed fix**: use `cli::TempIndex::new(r)`; drop the local type.

**How to verify**: concurrent `commit_selected` test. Not written. Whether two commits can overlap at all was not checked.

### 3. Title: Shelf patch import is not atomic and races on the entry id

**Summary**: `import_patch` (`crates/ide-vcs/src/shelf.rs:~978-1004`) checks existence then `create_dir`, writes `PATCH` straight to its final name, and does not clean up on failure. `write_entry` (`shelf.rs:741-780`) does it correctly. Found by static review; race needs two importers.

**Mechanism**: 1. Two imports pick the same id; the second `create_dir` fails with a raw OS error. 2. `PATCH` is written before `INFO`; `list()` treats `PATCH` as "entry exists". 3. A failure between writes leaves a truncated patch listed as a valid shelf.

**Expected vs actual**: expected, an entry appears whole or not at all; actual, partial entries possible.

**Proposed fix**: reuse `write_entry`.

**How to verify**: two parallel imports; fail the `INFO` write and check cleanup. Not run.

### 4. Title: Shelve reverts working files before the shelf entry is durable

**Summary**: `shelve` (`crates/ide-vcs/src/shelf.rs:~592-600`) persists the patch without `sync_all` and immediately runs `revert_files`. Suspected; not reproduced.

**Mechanism**: 1. Patch written via `NamedTempFile::persist`, no fsync. 2. `revert_files` restores HEAD and deletes new files. 3. A power loss may keep the revert and lose the patch. 4. The saved patch is never checked with `git apply --check`.

**Expected vs actual**: expected, the patch is durable and known to apply before the revert; actual, neither is guaranteed.

**Proposed fix**: `sync_all` before `persist`; `apply --check` on a temp index before `revert_files`.

**How to verify**: by code reading only; power loss was not simulated.

### 5. Title: Gutter hunks and diff text have no size limits

**Summary**: `Repo::line_hunks` (`crates/ide-vcs/src/lib.rs:~1370-1400`) and `diff_text` (`crates/ide-vcs/src/write.rs:~479-520`) load and diff whole blobs/outputs with no cap, unlike `staged_text.rs:150-165`. Suspected; callers' size guards were not read.

**Mechanism**: 1. Each gutter call loads and decodes the whole HEAD/index blob and runs a histogram diff. 2. `diff_text` runs `git diff` through the uncapped `run` into one String for IPC. 3. Editing a 30 MB tracked file repeats this per debounce.

**Expected vs actual**: expected, a size limit; actual, none by code reading.

**Proposed fix**: check the object header size first and return no hunks above a limit; cap diff output.

**How to verify**: open a large tracked text file, type, profile. Not done.

### 6. Title: Applying a shelf with `--3way` resets the index of cleanly applied files to HEAD

**Summary**: after `git apply --3way`, `apply_patch` (`crates/ide-vcs/src/patch.rs:~650-656`) runs `git reset -q -- <clean paths>`, which drops earlier staged state of those paths. Suspected; may be intended, the side effect is undocumented.

**Mechanism**: 1. Plain apply fails `--check`. 2. `--3way` stages what it applied. 3. `reset` to HEAD removes the user's earlier staging for those paths; a staged new file becomes untracked.

**Expected vs actual**: expected, the index as before unshelving; actual, HEAD for the clean paths.

**Proposed fix**: record the index (`write-tree`) before and restore those entries.

**How to verify**: stage a file, unshelve a patch touching it via the 3-way path, compare the index. Not run.

### 7. Title: Status index write-back guard compares only length and mtime

**Summary**: `index_writes.rs:7-30` stamps the index as (length, mtime); status writes its refreshed copy back only if the stamp holds (`status.rs:~477`). Suspected; not reproduced.

**Mechanism**: 1. Status stamps the index. 2. `git add` of an already staged file yields an index of the same length. 3. On coarse-mtime filesystems the stamp still holds. 4. Write-back replaces the external index with the stale one, unstaging that add.

**Expected vs actual**: expected, the write-back is skipped; actual, it may overwrite.

**Proposed fix**: add the trailing index checksum to the stamp and re-check after taking the lock.

**How to verify**: simulate same-length, same-mtime external write. Not run.

### 8. Title: Non-UTF-8 file names are altered in the CLI status fallback

**Summary**: `cli_status` and `cli_status_paths` decode `-z` output with `String::from_utf8_lossy` (`crates/ide-vcs/src/status.rs:551`, `:568`), so such names become U+FFFD. Suspected; the gix path was not read.

**Mechanism**: 1. CLI status returns exact bytes. 2. Lossy decoding replaces invalid bytes. 3. Rows carry a path that does not exist; stage, discard and open fail.

**Expected vs actual**: expected, the file is listed or explicitly marked unsupported; actual, a wrong path.

**Proposed fix**: parse records as bytes; map a non-UTF-8 name to an explicit "unsupported name" row, or keep an `OsString`.

**How to verify**: Latin-1-named file on Linux in the CLI status branch. Not run.
