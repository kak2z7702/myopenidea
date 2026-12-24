# Дизайн: общая блокировка npm-папки

Код читали на upstream/main 0fa5739f7, ничего не собирали и не запускали. Правим `crates/ide-tools/src/lib.rs`, тесты в `crates/ide-tools/src/tests.rs`.

## Что есть сейчас

- `install_npm` запускает npm или pnpm в `self.root`. Её зовёт только `install_for_runtime`.
- `replace::lock_tool(root, name)` берёт файловую блокировку `<root>/.locks/<name>` и не ждёт: если занято, возвращает `ErrorKind::AlreadyExists`. Блокирует и другой процесс, и другой поток этого же: второй открытый файл её не получит, на этом построен тест `another_process_installing_the_tool_is_left_alone`. Если файловая система блокировок не умеет, возвращает пустой `ToolLock`, и работа идёт без защиты.

## Решение

Константа `NPM_LOCK: &str = "npm"` и метод рядом с `install_npm`:

```rust
/// Waits for its turn on the npm prefix: every npm tool shares its `package.json`, lock file
/// and `node_modules`, and npm does not lock them itself.
fn lock_npm(&self, cancel: &CancellationToken, emit: Emit) -> IdeResult<replace::ToolLock> {
    let mut waiting = false;
    loop {
        if cancel.is_cancelled() {
            return Err(IdeError::cancelled());
        }
        match replace::lock_tool(&self.root, NPM_LOCK) {
            Err(e) if e.kind == ErrorKind::AlreadyExists => {}
            result => return result,
        }
        if !waiting {
            waiting = true;
            emit(InstallEvent::Line { text: "Waiting for another npm install to finish…".into() });
        }
        std::thread::sleep(Duration::from_millis(200));
    }
}
```

- `install_for_runtime` берёт блокировку для `Method::Npm` перед `before_replace` и отпускает после того, как прочитан результат (`self.info`), рядом с `lock` инструмента. Раньше отпускать нельзя: следующий npm перекладывает `node_modules`, из которого мы читаем версию и статус. `npm_manager` и `ensure_package_json` тоже оказываются под блокировкой: первый смотрит на `pnpm-lock.yaml`, второй создаёт `package.json`.
- Дедлока нет: блокировку инструмента берут только `owns_folder`, npm-инструменты к ним не относятся, поэтому обе сразу никто не держит.
- В `uninstall_for_runtime` вместо `InstallGuard::acquire(&format!("npm-…"))` берём `replace::lock_tool(&self.root, NPM_LOCK)?` на том же месте, до подсчёта общих зависимостей. Ждать здесь нельзя: у удаления нет ни отмены, ни журнала. Ошибку заменяем на `another npm tool is being installed or removed; try again when it finishes` с тем же `ErrorKind::AlreadyExists`: текст `lock_tool` назвал бы инструментом сам `npm`.

Опрос раз в 200 мс проще блокирующего `lock()`: тот нельзя отменить. Установка и так идёт на blocking-потоке.

## Крайние случаи

- Vue Language Server заданной версии ставится в свою папку (`vue::managed_prefix`), у неё своя `.locks`. Ждать общую папку он не будет, так и нужно.
- Процесс упал во время установки: ОС снимет блокировку сама.
- Второй вызов для того же инструмента по-прежнему присоединяется к первому через `install_slot` и до блокировки не доходит.
- Инструмента с именем `npm` в реестре нет, имя файла блокировки свободно.

## Не трогаем

`replace.rs`, `owns_folder`, `install_slot`, `update_guard`, команды npm, фронтенд.

## Чем доказываем

Тесты с поддельным `npm` в `tests.rs`. Настоящий npm не запускаем, поэтому в PR честно пишем: пересечение доказано, его последствия у npm не проверяли.

## Риски

- Зависший npm держит очередь, пока его не отменят. Сейчас он висит в одиночку.
- `lib.rs` и `tests.rs` правят открытые PR #12678 и #7981, возможен конфликт.
