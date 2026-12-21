Номера строк указаны по снимку main (на ветке `fork-tooling` ещё нет правок из proposal).

## Как сейчас

1. Фронтенд вызывает `commands.fsCreateFile(path)`.
2. `fs_create_file` (`crates/ide-host/src/ops/fs.rs`) объявлена как `pub fn`. Макрос `ide-command` выбирает `run: sync`, Tauri-адаптер получается обычным `#[tauri::command] pub fn` и выполняется на главном потоке (в `src-tauri/tests/commands.snap` строка `fs_create_file ... sync`).
3. Тело создаёт файл (EditorConfig `charset` или `ide_vfs::create_file`), дописывает BOM из «Create UTF-8 files with BOM» и зовёт `notify_vcs_of_created_file`. Для Perforce это `p4 add`, для SVN — `restore_recreated_files` под эксклюзивной блокировкой рабочей копии.
4. Здесь проблема: поход на сервер VCS и ожидание чужой блокировки идут на главном потоке, и замирают все окна. Соседние `fs_create_file_bytes` и `fs_set_writable` уже выполняются через `host.blocking`.

Где именно проблема: у `fs_create_file` режим `Sync`. Фикс переводит её в `Async` и убирает всю работу с главного потока.

## Решения

### Команда становится async, всё тело идёт в `host.blocking`

По образцу `fs_create_file_bytes`: `project = host.project(window).ok()` берём до перехода в пул, дальше всё замыкание (создание, BOM, уведомление VCS) выполняется в `host.blocking(move || ...)`. Ветка без проекта (`Err(_) => ide_vfs::create_file`) тоже внутри замыкания: диск на сетевом пути так же блокирует главный поток.

Почему так, а не `desktop_body = spawn`: `spawn` требует отдельного desktop-тела и не кладёт работу в нужный пул. `async` + `host.blocking` уже принят в этом файле, и серверный JSON-RPC обработчик получается из той же функции.

### Уведомление VCS ждём внутри команды

В proposal был вариант слать уведомление в фоне после ответа. Не берём. Фронтенд после создания открывает файл и читает статус VCS; при отложенном `p4 add` статус будет показывать файл «не добавленным», а ошибка из лога ни к чему не привяжется. Окно перестаёт зависать и без этого, потому что команда больше не на главном потоке. Порядок «файл, BOM, VCS» остаётся как есть.

### Сигнатура и trust

`#[command(trust = always)]` и `IdeResult<()>` остаются. В `src/bindings.ts` команда и так возвращает `Promise`, его не трогаем. Меняется только строка в `src-tauri/tests/commands.snap`: `sync` на `async`.

### `commands.snap` и общие файлы

`commands.snap` генерируется (`pnpm gen:bindings`, то есть `cargo test -p openidea --test export_bindings`). Руками его не правим: после правки кода запускаем генератор и коммитим результат. Если генератор тронул лишние строки, смотрим, почему.

Три change'а (`review-core-fs-create-file-main-thread`, `review-data-http-history-main-thread`, `review-net-ssh-secret-main-thread`) правят одни и те же файлы: `src-tauri/tests/commands.snap` и `src-tauri/tests/blocking_commands.rs`. Применяем строго по очереди, в одном worktree: сначала этот change, потом `review-data-http-history-main-thread`, потом `review-net-ssh-secret-main-thread`. Каждый — отдельным коммитом на своей ветке, следующий начинаем после коммита предыдущего. Этот change первый в цепочке по `crates/ide-host/src/ops/fs.rs` и `blocking_commands.rs`. Параллельно запускать нельзя: два исполнителя в `blocking_commands.rs` дают конфликты и гонку за `target/`.

### Тесты

- `src-tauri/tests/blocking_commands.rs`: добавляем `fs_create_file` в `OFF_MAIN_THREAD`. До фикса тест падает («synchronous commands run on the main thread»), после проходит. Пишется первым.
- `crates/ide-host/tests/integration/vcs_backends.rs`: в `Fake` добавляем `files_added`, который спит около 2 секунд и пишет путь в список. Тест вызывает `fs::fs_create_file(...)` и проверяет, что вызов вернул future (то есть это `async fn`, а не блокирующий вызов) и что синхронная команда на соседнем потоке за время сна выполнилась. Длительность в тест не зашиваем жёстко: проверяем порядок событий через каналы, а не секундомер.
- `crates/ide-host/tests/integration/svn.rs:153`: прямой вызов `fs::fs_create_file(...).unwrap()` получает `.await`.
- Остальные пять мест вызова с фронтенда меняться не должны. Подтвердить это можно только тестами фронтенда, которые гоняем без правок.

## Файлы

- `crates/ide-host/src/ops/fs.rs`: `fs_create_file` (async, `host.blocking`). `notify_vcs_of_created_file` не меняется.
- `src-tauri/tests/blocking_commands.rs`: имя в `OFF_MAIN_THREAD`.
- `src-tauri/tests/commands.snap`: через генератор.
- `crates/ide-host/tests/integration/vcs_backends.rs`, `crates/ide-host/tests/integration/svn.rs`: тесты.

## Не меняется

- Что создаётся на диске: EditorConfig `charset`, BOM, порядок «файл, BOM, VCS».
- Какие команды VCS запускаются.
- Сигнатура для фронтенда и trust.
- Остальные синхронные команды: их разбирает `review-core-sync-commands-main-thread`, этот change должен идти раньше него (общие `ops/fs.rs` и `blocking_commands.rs`).

## Deltas

Нет: наблюдаемое поведение не меняется, только поток выполнения (`skip_specs: true`, спеке нечего описывать).

## Риски

- Гонка порядка: две команды `fs_create_file` для одного пути теперь могут выполняться в пуле одновременно, раньше шли строго по очереди на главном потоке. Фронтенд так не делает; не проверяли, что нигде нет двух вызовов подряд без `await`.
- Длительность зависания и таймауты `p4` не измеряли; ручная проверка с недоступным `P4PORT` — только на машине с Perforce.
- Если генератор `commands.snap` изменит больше одной строки, значит в ветке есть чужие правки команд: остановиться и разобраться.
