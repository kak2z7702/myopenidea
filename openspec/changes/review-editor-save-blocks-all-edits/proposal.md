# Сохранение файла блокирует правки во всех открытых документах проекта

Тип — производительность. Находка статического ревью снимка `main` (02-2), severity medium. Путь в коде мы прошли по исходникам, задержку не измеряли.

## Проблема

В doc-комментарии `Documents` написано «Every document has its own lock», но каждая операция сначала берёт общий на проект `operations: ReentrantMutex<()>` (`crates/ide-workspace/src/documents.rs:100-103`, `with_doc` на `:600-608`). Значит, все операции над документами одного проекта идут по одной. Часть из них под этим локом делает медленную работу с диском.

Пример: пользователь печатает в `A.kt`, а в это время сохраняется `B.kt`, macOS.

1. UI: пользователь сохраняет `B.kt` явно или срабатывает автосохранение при смене вкладки или потере фокуса. Команда `doc_save` вызывает `Documents::save` на блокирующем потоке (`crates/ide-workspace/src/documents.rs:1177-1179`).
2. Блокирующий поток 1: `with_doc` берёт `operations` и слот `B`, дальше `write` и `save_buffer` (`:1224-1251`) и `ide_vfs::save_file` (`crates/ide-vfs/src/encoding.rs:560-601`). Там копируем старый файл в бэкап и делаем ему `sync_all`, потом обрезаем и пишем файл и снова `sync_all`. На macOS `sync_all` — это `F_FULLFSYNC`.
3. Тот же поток, всё ещё под `operations` и слотом `B`: вызываем observer'ов. `HistoryObserver::saved` (`crates/ide-host/src/project.rs:3929-3933`) вызывает `LocalHistory::record_saved`, тот пишет blob с `durable = true` через `write_atomic` (`crates/ide-workspace/src/history.rs:396-399`, `:313-329`). Это ещё один полный fsync.
4. Блокирующий поток 2: пользователь печатает в `A.kt`, `doc_edit` вызывает `Documents::edit` (`crates/ide-workspace/src/documents.rs:1030`), `with_doc` ждёт `operations`. Здесь расходится: правка в документе, не связанном с сохранением, ждёт три полных fsync чужого файла.
5. UI: `DocSync` держит в полёте одну правку (`src/editor/core/sync/DocSync.ts:232-254`), следующие нажатия встают в очередь за ней. `didChange` в LSP, обновление синтаксического дерева и всё, что ждёт версию `A.kt`, отстают на то же время.

Та же остановка случается:

- на первом нажатии в документе после открытия: `HistoryObserver::changed` вызывает `record_original` (`crates/ide-host/src/project.rs:3915-3927`, `crates/ide-workspace/src/history.rs:433`), он читает файл с диска и пишет blob, всё это внутри `edit`;
- пока открывается любой документ: `open` читает и декодирует файл до 512 MiB под `operations` (`crates/ide-workspace/src/documents.rs:651-658`, `MAX_OPEN_SIZE` в `crates/ide-vfs/src/encoding.rs:16`);
- пока поток watcher'а перечитывает файлы после `git checkout`: `reload_from_disk` проходит `with_doc` по каждому открытому файлу, читает, декодирует, делает diff (`crates/ide-workspace/src/documents.rs:1859-1933`);
- на Windows до 10 попыток по 100 мс на открытие или переименование занятого файла (`crates/ide-vfs/src/encoding.rs:404-405`, `:573`), всё под тем же локом.

Где именно проблема: проектный `operations` держится на всё время дисковой работы одного документа, и правки других документов ждут её.

## Что меняем

- `operations` оставляем для того, что требует атомарности на весь проект: workspace edit, перекладка ключей в `save_as`. Операции над одним документом (`edit`, `apply_edits*`, `snapshot`, `text_snapshot`, `save`) берут только слот документа. Workspace-транзакция по-прежнему может их исключить, если возьмёт слоты всех затронутых документов.
- Медленную работу observer'ов выносим из-под лока: `HistoryObserver::saved` и `changed` отдают текст и байты (их уже захватили) в фоновую очередь, порядок по одному пути сохраняется.
- В `open` и `reload_from_disk` читаем и декодируем файл до взятия лока, а под локом перепроверяем отметку файла на диске.

## Не меняется

- Порядок версий и событий observer'ов для одного документа.
- Гарантии workspace edit (preflight, commit, rollback).
- Формат и durability Local History: blob всё так же пишется с fsync, просто не под локом документов.
- Поведение сохранения: бэкап, запись на месте, fsync.

## Критерий проверки

- Тест в `crates/ide-workspace/tests/integration/documents.rs`: один поток в цикле сохраняет документ B на 5 MiB, второй замеряет время вызовов `edit` для документа A. До фикса p99 `edit` порядка времени fsync, после — микросекунды. Цифры не измеряли, это ожидание.
- Существующие тесты `ide-workspace` и `ide-host` зелёные, в частности тесты workspace edit.
- Замер на живом приложении (`pnpm perf` или ручной) пока не делали.

## Открытые вопросы

- Насколько велика задержка на реальных машинах, мы не измеряли. На macOS с `F_FULLFSYNC` ожидаем десятки миллисекунд на fsync, но это навскидку.
- Безопасно ли убрать `operations` из `save` при параллельном `save_as` или workspace edit: нужен разбор порядка локов. Связано с находкой о порядке registry и слота в `review-editor-minor-fixes`.
- Можно делать по частям: сначала вынести Local History в фон (самая простая правка), потом сужать `operations`. Решим, когда возьмём в работу.

## Текст для GitHub issue

Title: Saving a file blocks edits of every open document (project-wide `operations` lock held across fsync and disk I/O)

### Summary

`Documents` says "Every document has its own lock", but every public operation first takes the project-wide `operations` reentrant mutex (`crates/ide-workspace/src/documents.rs:100-103`, `with_doc` at `:600-608`). All document operations of a project therefore run one at a time, and several of them do slow disk work while holding it. Found by code review; latency not measured.

### Mechanism

Typing in `A.kt` while `B.kt` is saved (macOS):

1. UI: the user saves `B.kt` (explicit save or autosave on tab switch / focus loss). `doc_save` runs `Documents::save` on a blocking thread (`crates/ide-workspace/src/documents.rs:1177-1179`).
2. Blocking thread 1: `with_doc` takes `operations` and B's slot, then `write` / `save_buffer` (`:1224-1251`) / `ide_vfs::save_file` (`crates/ide-vfs/src/encoding.rs:560-601`): copies the old file to a backup and fsyncs it, truncates and writes the file, fsyncs it (`sync_all` is `F_FULLFSYNC` on macOS).
3. Same thread, still holding the locks: `HistoryObserver::saved` (`crates/ide-host/src/project.rs:3929-3933`) calls `LocalHistory::record_saved`, which stores a blob with `durable = true` via `write_atomic` (`crates/ide-workspace/src/history.rs:396-399`, `:313-329`), another full fsync.
4. Blocking thread 2: the user types in `A.kt`; `doc_edit` calls `Documents::edit` (`crates/ide-workspace/src/documents.rs:1030`), and `with_doc` waits for `operations`. An edit of an unrelated document waits for three fsyncs of another file.
5. UI: `DocSync` keeps one edit in flight (`src/editor/core/sync/DocSync.ts:232-254`), so later keystrokes queue behind it; LSP `didChange` and syntax updates for `A.kt` lag by the same amount.

The same stall happens:

- on the first keystroke after a document is opened (`HistoryObserver::changed` calls `record_original`, which reads the file and writes a blob, `crates/ide-host/src/project.rs:3915-3927`);
- while any document is opened (`open` reads and decodes up to 512 MiB under `operations`, `crates/ide-workspace/src/documents.rs:651-658`);
- while the watcher reloads open files after a `git checkout` (`reload_from_disk`, `:1859-1933`);
- on Windows, during up to 10 × 100 ms retries on a busy file (`crates/ide-vfs/src/encoding.rs:404-405`, `:573`).

### Expected vs actual

- Expected: editing one document is not delayed by saving, opening or reloading another.
- Actual (by code reading): every document operation in the project waits for the slowest disk operation in progress.

### Proposed fix

- Keep `operations` for project-wide atomicity (workspace edits, `save_as` re-keying); single-document operations (`edit`, `apply_edits*`, `snapshot`, `text_snapshot`, `save`) take only the document's slot. A workspace transaction can still exclude them by taking each touched slot.
- Move slow observer work out of the lock: `HistoryObserver::saved` / `changed` hand the already captured text/bytes to a background queue, keeping per-path ordering.
- In `open` / `reload_from_disk`, read and decode before taking the lock, then re-check the disk stamp under the lock.

### How to verify

A test in `crates/ide-workspace/tests/integration/documents.rs` that saves a 5 MiB document B in a loop on one thread and times `edit` calls on document A on another. Expected: edit p99 drops from fsync time to microseconds. Not measured yet; no numbers from a running app either.

## Решение

- Решение: берём с поправкой
- Приоритет: P1, сложность L
- Что поправить в proposal перед apply: нельзя просто убрать `operations` из with_doc; нужна общая схема исключения транзакций (rollback, close, save_as, copy_as, release_client_refs); при вынесении чтения перепроверять версию и идентичность документа. record_original читает исходник с диска, поэтому исходные данные захватить до перезаписи и сохранить порядок и гарантии записи. Зависание отрисовки всего окна не подтверждено, формулировку смягчить. Три fsync выполняются не всегда: история переиспользует существующие blob.
- Порядок и зависимости: после review-editor-minor-fixes 02-4 и 02-7 (общие write, save_as, reload_from_disk, operations). Общие файлы: documents.rs, workspace_edit.rs, history.rs, ide-host/src/project.rs. Пересекается с review-core-close-window-edit-lock (тот же `operations`): сначала его. Риск высокий.
- Не проверено: фактические задержки автосохранения.
