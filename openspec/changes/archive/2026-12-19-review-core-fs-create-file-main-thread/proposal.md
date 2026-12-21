# Создание файла в рабочей копии SVN или Perforce вешает главный поток

Тип — исправление (зависание UI). Нашли при статическом ревью снимка main. Код читали, в работающем приложении не воспроизводили, длительность зависания не измеряли.

## Проблема

1. Пользователь создаёт файл: New File в дереве проекта, шаблон файла, новый файл HTTP-запроса, Create test для Python или восстановление файла из лога VCS. Фронтенд вызывает `commands.fsCreateFile(path)` (`src/features/project-tree/fs.ts:36`, `src/features/http-client/index.ts:146`, `src/features/scratch/scratches.ts:34`, `src/features/vcs/logChanges.ts:425`, а также `src/features/templates/files/create.ts` и `src/editor/navigation/pythonCreateTest.ts` по соседнему отчёту, эти два места мы не перечитывали).
2. Макрос `ide-command` видит, что `fs_create_file` объявлена как обычная `fn`, без `async`, и выдаёт `run: sync` (`crates/ide-command/src/lib.rs:198-201`). Ветка `run: sync, body: derived` в `src-tauri/src/commands/mod.rs:94-107` порождает обычный `#[tauri::command] pub fn`. Tauri 2 выполняет такие команды на главном потоке, том же, что крутит цикл событий всех окон. Код в других местах на это рассчитывает: комментарий в `crates/ide-host/src/ops/sdk.rs:235` говорит про «a sync command's main thread».
3. `fs_create_file` (`crates/ide-host/src/ops/fs.rs:237-258`) пишет файл и сразу вызывает `notify_vcs_of_created_file` (`fs.rs:223-233`), синхронно, на том же потоке.
4. Дальше всё зависит от VCS проекта:
   - Perforce: `files_added` вызывает `Workspace::add` и запускает `p4 add -f <файл>` (`crates/ide-p4/src/backend.rs:682-684`, `crates/ide-p4/src/ops.rs:150-158`). Это поход на сервер Perforce; при протухшем тикете или недоступном сервере команда ждёт таймаута p4.
   - SVN: вызывается `restore_recreated_files`, а не `files_added`. Она идёт в `update_created_paths` (`crates/ide-svn/src/backend.rs:412-432`), которая берёт эксклюзивную блокировку рабочей копии (`exclusively`) и запускает `svn status`, а иногда и `svn revert`. Если в это время на другом потоке идёт `svn update` или коммит, главный поток ждёт его конца.
5. Здесь расходится: всё это время главный поток занят, поэтому не перерисовывается и не принимает ввод ни одно окно IDE, а не только дерево проекта. Соседняя `fs_set_writable` (`fs.rs:289-295`) по той же причине уже вынесена с главного потока, о чём прямо говорит её комментарий («Off the main thread: opening a file for edit can ask a server…»). Соседняя `fs_create_file_bytes` (`fs.rs:260-270`) делает ту же работу через `host.blocking`.

Где именно проблема: синхронная команда `fs_create_file` вызывает внешние процессы VCS и ждёт чужую блокировку на главном потоке Tauri.

## Что меняем

- Делаем `fs_create_file` `async` и выполняем тело (создание файла и уведомление VCS) в `host.blocking(...)`, как в `fs_create_file_bytes`.
- Думаем, не стоит ли уведомлять VCS в фоне, уже после ответа команды, чтобы медленный `p4 add` не задерживал открытие нового файла в редакторе. Ошибку тогда пишем в лог, как сейчас.

## Не меняется

- Что именно создаётся на диске: EditorConfig `charset`, BOM для новых файлов.
- Какие команды VCS запускаются и в каком порядке.
- Сигнатура команды для фронтенда: в `src/bindings.ts` она и так возвращает `Promise`.

## Критерий проверки

- Тест в `ide-host`: у `__cmd_fs_create_file::COMMAND.mode` режим `Async` или `Spawn`, не `Sync`.
- Тест с фейковым VCS-бэкендом, у которого `files_added` спит 2 секунды: команда возвращает future, а параллельная синхронная команда за это время успевает выполниться.
- Вручную: рабочая копия Perforce с остановленным сервером (или `P4PORT` на недоступный адрес), New File в дереве. До фикса замирает всё окно, после фикса окно отзывчиво. Не измеряли.

## Открытые вопросы

- Уведомлять VCS в фоне или ждать его внутри команды? В фоне быстрее, но фронтенд может прочитать статус VCS до того, как `p4 add` закончится.
- То же правило стоит закрепить для всех синхронных команд, это отдельный change `review-core-sync-commands-main-thread`.

## Текст для GitHub issue

Title: Creating a file in an SVN or Perforce working copy blocks the UI main thread

**Summary**

`fs_create_file` is a sync `#[command]`, so on desktop it runs on the Tauri main thread. After writing the file it synchronously notifies the VCS backend, which runs `p4 add` or `svn status`/`svn revert` under the working copy's exclusive lock. While that runs, every IDE window stops repainting and handling input. Found by code reading; not reproduced in the running app, freeze duration not measured.

**Mechanism**

1. The user creates a file (Project tree › New File, a file template, HTTP client new request file, Python Create test, restoring a file from the VCS log). The frontend calls `commands.fsCreateFile` (`src/features/project-tree/fs.ts:36`, `src/features/http-client/index.ts:146`, `src/features/scratch/scratches.ts:34`, `src/features/vcs/logChanges.ts:425`).
2. `fs_create_file` (`crates/ide-host/src/ops/fs.rs:237-258`) is a plain `fn`, so `ide-command` emits `run: sync` (`crates/ide-command/src/lib.rs:198-201`) and the derived adapter is a plain `#[tauri::command] pub fn` (`src-tauri/src/commands/mod.rs:94-107`). Tauri 2 runs it on the main thread.
3. After writing the file it calls `notify_vcs_of_created_file` (`fs.rs:223-233`) on the same thread.
4. Perforce: `files_added` runs `p4 add -f <file>` (`crates/ide-p4/src/backend.rs:682-684`, `crates/ide-p4/src/ops.rs:150-158`), a server round trip that waits for the p4 timeout when the server is slow or unreachable. SVN: `restore_recreated_files` takes the working copy's exclusive lock and runs `svn status` (and possibly `svn revert`) (`crates/ide-svn/src/backend.rs:412-432`); it also waits for any svn operation already holding that lock.
5. The main thread is blocked for the whole time. `fs_set_writable` right next to it (`fs.rs:289-295`) was already moved off the main thread for exactly this reason, and `fs_create_file_bytes` (`fs.rs:260-270`) already uses `host.blocking`.

**Expected vs actual**

- Expected: creating a file never freezes other windows, whatever the VCS server does.
- Actual: all windows freeze until `p4`/`svn` returns.

**Proposed fix**

- Make `fs_create_file` `async` and run its body in `host.blocking(...)`, like `fs_create_file_bytes`.
- Optionally notify the VCS in the background after the reply, logging failures as today.

**How to verify**

- Unit test: `__cmd_fs_create_file::COMMAND.mode` is not `Mode::Sync`.
- Test with a fake VCS backend whose `files_added` sleeps 2 s: the command returns a future and a concurrent sync command completes meanwhile.
- Manual: Perforce workspace with the server stopped (or `P4PORT` pointing to an unreachable address), New File in the project tree. Before: the whole window freezes until the p4 timeout. After: the UI stays responsive. Not measured yet.

## Решение

- Решение: берём
- Приоритет: P0, сложность S
- Что поправить в proposal перед apply: сделать команду `async` с `host.blocking` по образцу `fs_create_file_bytes`. Уведомление VCS дождаться внутри команды, сохранив порядок, EditorConfig и BOM. Обновить прямой вызов в `crates/ide-host/tests/integration/svn.rs:153`. Подтверждены все шесть фронтенд-вызовов.
- Порядок и зависимости: `crates/ide-host/src/ops/fs.rs`, `src-tauri/tests/blocking_commands.rs`. Делать до `review-core-sync-commands-main-thread` (соседние функции `ops/fs.rs` и общий тест), в одном файле последовательно. С `review-x-usage-previews-whole-files` (`fs_read_texts`) параллельно можно. Первая волна, изменения `blocking_commands.rs` поручить одному исполнителю.
- Не проверено: таймауты Perforce и длительность блокировки SVN.
