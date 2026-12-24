# Дизайн: сброс памяти не трогает чужие файлы

Код читали на upstream/main d9976c2dc. Правим один файл: `crates/ide-agent/src/memory.rs`.

## Что есть сейчас

- `reset_provider_memory` удаляет всё, что вернул `markdown_files(dir, 2)`: `*.md` в самой папке и в её прямых подпапках. Так устроены ветки `"claude"` и `"codex"`.
- `markdown_files` зовёт `files_matching_suffix`, а тот проверяет папку через `path.is_dir()` и заходит по ссылкам.
- `claude_auto_memory_dirs` первой отдаёт папку из `autoMemoryDirectory`, дальше папки памяти проектов. Пути она возвращает как есть, не раскрывая ссылок.

## Решение

### Ссылки

Обход не меняем, отбираем файлы только перед удалением. Рядом с `markdown_files` добавляем функцию:

```rust
/// The notes a reset of the memory folder `dir` deletes. A link inside it leads to files that
/// aren't the agent's memory, so those stay; `dir` itself may be a link to where the notes live.
fn resettable_notes(dir: &Path) -> Vec<PathBuf> {
    let owned = |folder: &Path| folder == dir || std::fs::symlink_metadata(folder).is_ok_and(|m| m.is_dir());
    markdown_files(dir, 2).into_iter().filter(|f| f.parent().is_some_and(owned)).collect()
}
```

Глубина обхода 2, поэтому родитель файла — либо сама папка, либо её прямая подпапка, и одной проверки родителя хватает. `symlink_metadata` не идёт по ссылке: для ссылки на папку `is_dir()` равен `false`. Для junction на Windows Rust отвечает так же; на Windows мы это не запускали. Такая же проверка уже есть в `monorepo_subdirs`.

В ветках `"claude"` и `"codex"` вместо `markdown_files(…, 2)` вызываем `resettable_notes(…)`.

Почему не чиним `files_matching_suffix`: через неё ищутся и правила (`.claude/rules`, `.github/instructions`, `.cursor/rules`), где ссылки на общие папки — обычное дело. Они пропали бы из списка.

### Домашняя папка

До первого удаления ветки `"claude"` и `"codex"` проверяют все свои папки общей функцией. У Codex путь папки фиксирован, но сама `memories` или `memories_v2` может быть ссылкой.

```rust
fn refuse_home_folder(agent: &str, dirs: &[PathBuf], home: &Path) -> Result<(), String> {
    let real = |p: &Path| ide_core::canonicalize(p).unwrap_or_else(|_| p.to_path_buf());
    let real_home = real(home);
    match dirs.iter().find(|dir| real_home.starts_with(real(dir))) {
        Some(dir) => Err(format!("{agent}'s memory folder `{}` contains your home folder, so nothing was deleted", dir.display())),
        None => Ok(()),
    }
}
```

`starts_with` сравнивает пути по частям и закрывает оба случая: папка равна домашней или лежит выше. Раскрытые пути нужны, потому что настройка может вести в домашнюю папку через ссылку, а на macOS временные папки в тестах сами лежат за ссылкой `/var`. Другой регистр на macOS раскрытие тоже приводит к настоящему имени.

Ошибка дойдёт до страницы сама: `agent_memory_reset_provider` заворачивает её в `IdeError::invalid`, а `runMutation` в `MemoryPage.tsx` показывает. Тексты ошибок этого модуля не переводятся, в каталоги строк ничего не добавляем.

## Крайние случаи

- Ссылка на файл, например `MEMORY.md`, ведущий в dotfiles: `remove_file` удаляет саму ссылку, цель цела. Так и сейчас, оставляем.
- Папка памяти сама ссылка: `folder == dir`, чистим как раньше.
- Заметки за внутренней ссылкой остаются в списке после сброса. Их можно удалить по одной.
- `"~"` без косой черты `claude_auto_memory_dirs` отбрасывает как относительный путь, а `"~/"` превращается в домашнюю папку.
- Отказ действует на весь сброс агента, включая память проекта у Claude и вторую папку у Codex: частичное удаление вместе с ошибкой запутало бы.

## Не трогаем

`files_matching_suffix`, `markdown_files`, `claude_auto_memory_dirs`, `discover_memories`, `delete_memory`, ветку `"hermes"`, фронтенд, `src/bindings.ts`.

## Чем доказываем

Три новых теста в `mod tests` того же файла, все падают до правки. Приложение не запускаем: Reset там работает с настоящей домашней папкой.

## Известные ограничения

- macOS: путь вида `/System/Volumes/Data/Users/…` раскрытие не сводит к `/Users/…`, поэтому домашняя папка, записанная так в `autoMemoryDirectory`, по коду пройдёт мимо отказа (проверяли только раскрытие пути, сам сброс так не запускали). Не чиним: так путь руками почти не пишут.

## Риски

- Кто-то мог намеренно собрать память из ссылок на подпапки, и сброс перестанет её чистить. Для необратимого удаления это верное умолчание.
