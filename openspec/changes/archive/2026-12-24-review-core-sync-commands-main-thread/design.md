# Дизайн: девять команд с вводом-выводом уходят с главного потока

Код читали на upstream/main 120038144, ничего не запускали. Номера строк могут съехать, ищите по именам функций. Пути — от корня worktree. Если `proposal.md` расходится с этим файлом, верен этот файл: варианты А и Б, разрешительный список и текст для issue в работу не берём.

## Объём

Команды в `crates/ide-host/src/ops`, объявленные обычной `pub fn`:

| Команда                 | Файл              | Что делает на главном потоке                   |
| ----------------------- | ----------------- | ---------------------------------------------- |
| `history_put_label`     | `history.rs`      | дописывает индекс локальной истории            |
| `xcode_bsp_setup`       | `xcode_bsp.rs`    | читает корень проекта, ищет программы в `PATH` |
| `db_console_path`       | `db.rs`           | создаёт каталог и файл                         |
| `db_consoles`           | `db.rs`           | читает каталог, может создать файл             |
| `db_consoles_dir`       | `db.rs`           | создаёт каталог                                |
| `fs_create_dir`         | `fs.rs`           | создаёт каталог                                |
| `fs_scratches_dir`      | `fs.rs`           | создаёт каталог                                |
| `term_available_shells` | `term.rs`         | читает `/etc/shells`, ищет оболочки в `PATH`   |
| `vcs_detected_git`      | `vcs/commands.rs` | при первом вызове ищет `git` в `PATH`          |

Синхронная команда получает `Mode::Sync`, и Tauri выполняет её на главном потоке. `pub async fn` получает `Mode::Async`, адаптеры и обработчик сервера макрос выводит сам.

## Образцы

- PR #11504 (настройки) и #11557 (MCP): команда становится `async`, тело уходит в `blocking`, имена добавляются в `OFF_MAIN_THREAD`, `commands.snap` перегенерируется.
- В том же коде: `history_list_dir` в `history.rs`, `fs_create_file_bytes` в `fs.rs`, `term_store_image` в `term.rs`.

## Решения

1. Каждая команда — `pub async fn`, вся работа с диском внутри `blocking`. Просто поставить `async` мало: тест на `Mode` позеленеет, но ввод-вывод займёт рабочий поток tokio.
2. Помощники есть в `ops/mod.rs`, новых не заводим:
   - `blocking(...)` — когда замыкание возвращает `IdeResult`;
   - `host.blocking(...)` — то же, когда в команде уже есть `host`;
   - `blocking_value(...)` — когда ошибки быть не может.
3. Из `host` и `project` в замыкание уходят только копии нужного: `host.data_dir.clone()`, `Arc` проекта. `host.project(window)?` зовём до `blocking`, как соседние команды.
4. `term_available_shells` и `vcs_detected_git` сохраняют типы `Vec<String>` и `Option<String>`: `blocking_value(...).await.unwrap_or_default()`. С `IdeResult` поменялся бы `src/bindings.ts`, и сломались бы места, которые зовут их без `call()` (`TerminalView.tsx`, `settings/pages/tools.tsx`, `settings/pages/vcs.tsx`).
5. `fs_create_dir` и `term_available_shells` не получают `host`, берут `super::blocking` и `super::blocking_value`. Лишний параметр не добавляем.
6. `console_dir` в `db.rs` принимает `data_dir: &Path` вместо `host: &Host` и вызывается внутри замыкания: она создаёт каталог. Других вызовов, кроме `db_console_path` и `db_consoles`, у неё нет.

### Гонка при создании консолей

Главный поток выполнял эти команды по очереди. После правки:

1. Вызов А `db_consoles(create: true)` читает каталог и видит, что последняя консоль `console_1.sql`.
2. Вызов Б читает каталог до того, как А создал файл, и видит то же самое.
3. Оба выбирают `console_2.sql`. Здесь проблема: второй `fs::write` обнуляет файл, который первый уже отдал пользователю.

То же с `console.sql` в `db_console_path`: между `exists()` и `fs::write` файл может появиться.

Закрываем одной функцией в `db.rs`:

```rust
/// Creates `path` empty unless it exists; whether it did. Two calls can run at once, and a
/// console that already has text must not be truncated.
fn create_empty(path: &Path) -> std::io::Result<bool> {
    match std::fs::OpenOptions::new().write(true).create_new(true).open(path) {
        Ok(_) => Ok(true),
        Err(e) if e.kind() == std::io::ErrorKind::AlreadyExists => Ok(false),
        Err(e) => Err(e),
    }
}
```

- `db_console_path` зовёт `create_empty(&file)?` и результат не смотрит.
- `db_consoles` при `create` сначала пробует `console.sql`. Если файл уже был, берёт следующий номер и увеличивает его, пока `create_empty` не вернёт `true`. Именно этот файл добавляет в список.

Мьютекс не нужен: `create_new` атомарен и на двух процессах с общим каталогом данных.

### Порядок остальных команд

- `history_put_label`: запись идёт под `state.lock()` в `ide_workspace::history`, индекс не перемешается. Фронтенд ждёт ответа (`localHistoryActions.ts`).
- `fs_create_dir`: все четыре вызова на фронтенде ждут ответа, прежде чем писать в каталог.
- `db_consoles_dir`, `fs_scratches_dir`: `create_dir_all` повторять безопасно.
- `term_available_shells`, `vcs_detected_git`, `xcode_bsp_setup` только читают.

## Инварианты

- `src/bindings.ts` не меняется. Меняются только девять строк `src-tauri/tests/commands.snap`, с `sync` на `async`.
- Ошибки прежние: пустая метка, неверный id источника (`../x`), нет проекта у окна.
- `trust` у команд, списки `domain!` и порядок консолей (`console.sql`, затем по номерам) прежние.

## Не трогать

- `vcs_changelists_save`: синхронна намеренно, рядом комментарий про порядок сохранений.
- `term_default_shell`, `term_write`, `term_resize` и остальные синхронные команды, `#[desktop_command]` в `src-tauri`.
- Макрос `ide-command`, `src-tauri/src/commands/mod.rs`, фронтенд.
- `newConsole` в `src/features/database/store.ts`: при двух быстрых вызовах оба могут открыть одну консоль. Так и сейчас, данные не теряются.

## Delta

Не нужна (`skip_specs: true`): команды делают то же самое, меняется поток. Какой поток выполняет команду, по `openspec/config.yaml` место в design.

## Чем доказываем

- `src-tauri/tests/blocking_commands.rs` с девятью именами падает до правки и проходит после. Он проверяет только режим команды, поэтому тело каждой отдельно смотрим глазами.
- Тест на параллельное создание консолей. До правки он не нужен: гонку открывает сама правка.
- Задержку не меряем: выигрыш виден только на медленном диске или мёртвой сетевой папке в `PATH`. В PR пишем это прямо.

## Риски

- Открытый чужой PR #11592 тоже меняет `ops/db.rs`. Если его вольют раньше, возможен конфликт при ребейзе, по смыслу не пересекаемся.
- Общий файл `blocking_commands.rs` часто правят. Новые имена добавляем одним блоком в конец списка.
