# Синхронные команды ide-host выполняются на главном потоке, часть из них ходит на диск

> Берём в работу точечный перевод девяти команд. Решения — в `design.md`, шаги — в `tasks.md`; если текст ниже с ними расходится, верны они. Смену умолчания (вариант А), разрешительный список синхронных команд и текст для issue в этот change не берём, решение мейнтейнера не нужно. Сверено с upstream/main 120038144.

Тип — производительность и стабильность (подвисания UI). Нашли при статическом ревью снимка main. Что команды идут на главный поток, видно по коду; задержку каждой команды не измеряли.

## Проблема

1. Разработчик объявляет команду в `ide-host` обычной `fn` с `#[command]`, без `async` и без `desktop_body`. Макрос `ide-command` выдаёт для неё `run: sync` и `Mode::Sync` (`crates/ide-command/src/lib.rs:198-209`). Таких команд в `crates/ide-host/src` около 127 (сверка 2026-12-22, скриптом по `#[command(` с `pub fn` на следующей строке и без `desktop_body`; число приблизительное).
2. Ветка `run: sync, body: derived` в `src-tauri/src/commands/mod.rs:94-107` порождает обычный `#[tauri::command] pub fn`. Tauri 2 выполняет его на главном потоке, который рисует и обрабатывает ввод всех окон.
3. Большая часть таких команд только читает состояние в памяти, и это нормально. Но некоторые ходят на диск или ищут программы в `PATH`:
   - `history_put_label` (`crates/ide-host/src/ops/history.rs:18-23`) дописывает строку в индекс локальной истории (`crates/ide-workspace/src/history.rs:293-307`, `:603-619`);
   - `xcode_bsp_setup` (`crates/ide-host/src/ops/xcode_bsp.rs:106-115`) читает корень проекта и ищет в `PATH` до двух инструментов;
   - `db_consoles` (`crates/ide-host/src/ops/db.rs:785-801`) делает `read_dir` и может создать файл;
   - `vcs_changelists_save` (`crates/ide-host/src/ops/vcs/commands.rs:3714-3721`) пишет JSON;
   - `fs_scratches_dir` и `fs_create_dir` (`crates/ide-host/src/ops/fs.rs:273-285`) создают каталоги;
   - `term_available_shells` (`crates/ide-host/src/ops/term.rs:262-264`, `crates/ide-terminal/src/lib.rs:1119-1152`) читает `/etc/shells`, ищет пять оболочек во всех каталогах `PATH` и делает `canonicalize` для каждого кандидата; фронтенд зовёт её один раз, при первом открытии меню сессий терминала (`src/features/terminal/TerminalView.tsx:397`, `:622`);
   - `vcs_detected_git` (`crates/ide-host/src/ops/vcs/commands.rs:2369-2372`) при первом вызове ищет `git` в `PATH` (`crates/ide-vcs/src/cli.rs:136`).
4. Здесь расходится: на здоровой машине всё это быстро, но если домашний каталог на сетевом диске, профиль Windows проверяет антивирус, диск занят, а в `PATH` есть отвалившийся NFS или SMB, каждый `stat` может занять секунды. Всё это время замирают все окна.
5. Правило из CLAUDE.md («Long work never blocks the UI thread or a Tauri command thread») сейчас держится только на ревью. Ни макрос, ни тест не замечают новую синхронную команду с вводом-выводом. Команды переводили на `desktop_body = spawn` по одной, когда уже стреляло (`crates/ide-host/src/ops/project.rs:117`, `:205`, `:227`, `:249`).

Где именно проблема: по умолчанию синхронная команда попадает на главный поток, и ничто не мешает положить в неё работу с диском.

## Что меняем

Вариантов два, выбрать должен мейнтейнер.

- Вариант А, перевернуть умолчание. Синхронные адаптеры генерируем как `#[tauri::command(async)]`: Tauri выполняет их в пуле, а не на главном потоке. Для дешёвых команд, где важен порядок, оставляем явный атрибут (например `#[command(trust = …, main_thread)]`). Кандидаты: `term_write`, `term_resize`, `run_stdin`, `run_resize`, `cancel_request`, `mcp_set_focused_editor`, `vcs_changelists_save` (у неё прямо написано, что она синхронна ради порядка сохранений, `commands.rs:3714-3715`).
- Вариант Б, точечно. Переводим перечисленные выше команды на `async` с `host.blocking`, а в тест по каталогу команд добавляем список разрешённых синхронных. Новая синхронная команда вне списка роняет тест.

В обоих вариантах добавляем тест по `commands::declarations()` (`src-tauri/src/commands/mod.rs:233`): каждая команда с `Mode::Sync` есть в списке разрешённых.

Главный риск варианта А — порядок. Сейчас главный поток выполняет синхронные команды одного окна строго по очереди. После смены два быстрых `term_write` могут попасть на разные потоки пула и переставиться. Поэтому такие команды остаются в списке, а каждую команду, меняющую состояние, придётся просмотреть.

## Не меняется

- Сигнатуры команд для фронтенда (`src/bindings.ts`): синхронные адаптеры уже возвращают `Promise`.
- Поведение `openidea-server`: там команды и так идут через JSON-RPC в `spawn_blocking`.
- Команды, которые уже `async` или с `desktop_body`.

## Вне объёма

- `vcs_changelists_save`: синхронна намеренно, ради порядка сохранений.
- Остальные синхронные команды, `#[desktop_command]` и умолчание макроса.

## Критерий проверки

- Юнит-тест по каталогу команд (см. выше) проходит, а при добавлении новой синхронной команды вне списка падает.
- `pnpm perf` до и после, с упором на задержку взаимодействия при открытых Settings и списке консолей БД. Не измеряли.
- Вручную: добавить в `PATH` каталог на недоступной сетевой шаре и открыть меню сессий терминала. До фикса окно замирает на время поиска, после фикса нет. Не измеряли.

## Открытые вопросы

- Вариант А или Б? А решает проблему навсегда, но требует просмотреть порядок у всех команд, меняющих состояние. Б дешевле, но список разрешённых придётся поддерживать. Нужно решение мейнтейнера (`needs-decision`).
- Команды `#[desktop_command]` из `src-tauri` мы не просматривали, среди них тоже могут быть синхронные с вводом-выводом.
- `settings_get` и `settings_set` вынесены в отдельный change `review-core-settings-get-keychain-main-thread`, `fs_create_file` — в `review-core-fs-create-file-main-thread`.

## Сверка 2026-12-22

Живо частично, польза средняя на сетевых дисках и низкая на обычной машине. Сверяли по upstream/main 87f5a2882.

- `agent_mcp_save` и `agent_mcp_import` уже async (PR #11557), из списка убраны.
- Остались синхронными и ходят на диск: `history_put_label` (`ops/history.rs:20`), `xcode_bsp_setup` (`ops/xcode_bsp.rs:108`), `db_console_path`, `db_consoles`, `db_consoles_dir` (`ops/db.rs:885`, `:898`, `:932`), `fs_create_dir`, `fs_scratches_dir` (`ops/fs.rs:365`, `:372`), `term_available_shells` (`ops/term.rs:292`), `vcs_detected_git` (`ops/vcs/commands.rs:2492`), `vcs_changelists_save` (`:3844`, намеренно, ради порядка). Файлы в `crates/ide-host/src`.
- `xcode_bsp_setup` фронтенд зовёт после открытия любого доверенного проекта (`src/features/tools/xcodeBsp.ts:106`).
- Тест уже есть: `src-tauri/tests/blocking_commands.rs`, список `OFF_MAIN_THREAD`. Он перечисляет запрещённые синхронные команды. Разрешительный список из варианта Б — отдельное решение мейнтейнера.
- Точечный перевод перечисленных команд решения не требует: тем же путём уже слиты #10648, #11455, #11471, #11504, #11557 и #11628. Предлагаем взять только его: девять команд без `vcs_changelists_save`, один PR.
- Ловушка: `db_consoles` с `create` выбирает следующий номер чтением каталога и пишет через `fs::write` (`ops/db.rs:911-920`). Вне главного потока два быстрых вызова получат один номер, поэтому файл создаём через `create_new`.

Чем доказать: имена команд добавить в `OFF_MAIN_THREAD`, до правки тест падает.

## Текст для GitHub issue

Title: Sync `#[command]`s run on the UI main thread, and several of them do disk or PATH I/O

**Summary**

Every `ide-host` command declared as a plain `fn` (about 135 of them) gets a derived Tauri adapter that runs on the main thread. Most only read in-memory state, but several touch the file system or search `PATH`. On a slow disk, network home directory or a `PATH` entry on a dead network mount, each call freezes all windows. Nothing enforces the "long work never blocks the UI thread" rule. Threading confirmed by code; per-command latency not measured.

**Mechanism**

1. `ide-command` turns a non-async `#[command]` without `desktop_body` into `run: sync` / `Mode::Sync` (`crates/ide-command/src/lib.rs:198-209`).
2. The `run: sync, body: derived` arm in `src-tauri/src/commands/mod.rs:94-107` emits a plain `#[tauri::command] pub fn`, which Tauri 2 runs on the main thread.
3. Examples of sync commands that do I/O:
   - `history_put_label` (`crates/ide-host/src/ops/history.rs:18-23`) appends to the local history index (`crates/ide-workspace/src/history.rs:293-307`);
   - `xcode_bsp_setup` (`crates/ide-host/src/ops/xcode_bsp.rs:106-115`): `read_dir` of the root plus a `PATH` search for three tools;
   - `db_consoles` (`crates/ide-host/src/ops/db.rs:785-801`): `read_dir`, may create a file;
   - `vcs_changelists_save` (`crates/ide-host/src/ops/vcs/commands.rs:3714-3721`): writes JSON;
   - `agent_mcp_save`, `agent_mcp_import` (`crates/ide-host/src/ops/agent.rs:1526`, `:1584`): write settings files;
   - `fs_scratches_dir`, `fs_create_dir` (`crates/ide-host/src/ops/fs.rs:273-285`);
   - `term_available_shells` (`crates/ide-host/src/ops/term.rs:262-264`, `crates/ide-terminal/src/lib.rs:1119-1152`): reads `/etc/shells`, searches every `PATH` directory for five shells and canonicalizes each candidate; called when the first terminal opens (`src/features/terminal/TerminalView.tsx:391-393`);
   - `vcs_detected_git` (`crates/ide-host/src/ops/vcs/commands.rs:2369-2372`): `PATH` lookup for `git` on first call.
4. While any of these waits on the disk, every window stops repainting and handling input.
5. Commands have been moved to `desktop_body = spawn` one at a time after problems showed up (`crates/ide-host/src/ops/project.rs:117`, `:205`, `:227`, `:249`); no test catches a new sync command with I/O.

**Expected vs actual**

- Expected: commands that touch the disk or `PATH` never run on the UI thread.
- Actual: they do, by default, unless the author remembers to make them `async`.

**Proposed fix** (needs a maintainer decision)

- Option A: flip the default. Derive sync adapters as `#[tauri::command(async)]` and keep an explicit opt-in (e.g. `main_thread`) for cheap, ordering-sensitive commands such as `term_write`, `term_resize`, `run_stdin`, `run_resize`, `cancel_request`, `mcp_set_focused_editor`, and `vcs_changelists_save` (its comment says it is sync on purpose so saves land in order). Risk: today the main thread serialises sync commands of a window; after the change, every state-mutating command needs a check for reordering.
- Option B: move the commands listed above to `async` + `host.blocking`, and keep an allow-list of sync commands.
- Either way: add a test over `commands::declarations()` (`src-tauri/src/commands/mod.rs:233`) that fails when a `Mode::Sync` command is not on the allow-list.

**How to verify**

- The catalogue test passes, and fails when a new sync command is added outside the allow-list.
- `pnpm perf` before/after, focused on interaction latency with Settings or the DB console list open. Not measured yet.
- Manual: put a directory on an unreachable network share into `PATH`, open the first terminal tab. Before: the window freezes while the shell search stats it. After: no freeze. Not measured yet.

## Решение

- Решение: ждёт мейнтейнера (принятое решение ниже). Подтверждение частичное.
- Приоритет: P1, сложность M (вариант Б)
- Что поправить в proposal перед apply:
  - Убрать из точечной части шесть MCP-команд, включая `agent_mcp_save` и `agent_mcp_import`: они за `review-agents-mcp-settings-main-thread`. Упорядочивание `update_mcp_maps` тоже там.
  - Исправить ошибки в описании: Xcode ищет максимум два инструмента, меню оболочек загружается при открытии списка сессий (`TerminalView.tsx:618`), поиск в `PATH` прекращается после первого совпадения. Утверждение, что серверный путь уже целиком на `spawn_blocking`, слишком широкое.
  - Добавить `db_consoles_dir:821` (создаёт каталог). Сначала обеспечить последовательность сохранений `vcs_changelists_save` (общий `.json.tmp`, порядок намеренный) и безопасное создание консолей (следующий номер выбирается чтением каталога).
  - Файлы: `crates/ide-host/src/ops/{history.rs,xcode_bsp.rs,db.rs,fs.rs,term.rs,vcs/commands.rs}`, `crates/ide-host/tests/integration/db_consoles.rs`, `src-tauri/tests/blocking_commands.rs`.
- Порядок и зависимости: после `review-core-fs-create-file-main-thread` (`ops/fs.rs`), после решения мейнтейнера; затем зафиксировать итоговый список Sync. Согласовать с `review-core-settings-get-keychain-main-thread` (политика режимов), `review-data-http-history-main-thread` (добавляет команды в тот же `OFF_MAIN_THREAD`, согласовать до фиксации списка), `review-data-db-split-main-thread` и `review-data-minor-fixes` (общий `ops/db.rs`, разные функции, параллельно). Третий шаг очерёдности Codex.
- Не проверено: частота и длительность блокировок (на недоступной сетевой ФС возможен P0), каждая из 135 команд по отдельности, внешний исходный код Tauri.

### Принятое решение

- Вариант: Б, точечный перевод опасных команд на `host.blocking` или `blocking_value` плюс разрешительный список Sync-команд в существующей проверке каталога (`OFF_MAIN_THREAD`). Умолчание генерации не меняем, `trust`, единственное объявление команды и генерацию адаптеров сохраняем.
- Почему: вариант А (смена умолчания на `async`) требует аудита всех изменяющих состояние команд и рискует переставить вызовы, а `#[tauri::command(async)]` сам по себе не гарантирует `spawn_blocking`.
- Мейнтейнеру подтвердить: что список разрешённых Sync-команд нужно сопровождать, и что глобальную смену режима откладываем до отдельного аудита. Нужен label `needs-decision`.
