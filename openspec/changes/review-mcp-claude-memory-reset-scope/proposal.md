# Сброс памяти Claude удаляет все .md в настроенной папке и ходит по симлинкам

Тип — ошибка, возможна потеря данных. Нашли при статическом ревью main (13m-3); код перечитали, ничего не собирали и не запускали, удаление не воспроизводили.

## Проблема

1. Пользователь указывает в `~/.claude/settings.json` ключ `autoMemoryDirectory`: абсолютный путь или `~/…`. Это может быть папка с заметками или даже домашний каталог.
2. Пользователь нажимает Reset для провайдера Claude. Команда `agent_memory_reset_provider` помечена `trust = always`, то есть работает и в проекте без доверия (`crates/ide-host/src/ops/agent.rs:2395-2396`).
3. `reset_provider_memory` (`crates/ide-agent/src/memory.rs:786`) вызывает `claude_auto_memory_dirs` (`memory.rs:898`). Функция берёт путь из настройки как есть: проверяет только, что это существующая папка. Похожа ли она на папку памяти, не смотрит.
4. Здесь расходится первое: для каждой такой папки `markdown_files(dir, 2)` собирает все `*.md` на двух уровнях вглубь, и каждый файл удаляется через `remove_file`. Список, который пользователь видит в UI как память, функция не использует.
5. Здесь расходится второе: `files_matching_suffix` (`memory.rs:1312`) решает «это папка» через `path.is_dir()`, а он идёт по симлинкам. Симлинк на каталог вне папки памяти спускается как обычный, и `.md` из него удаляются тоже.

Читается только `settings.json` из `~/.claude`; настройки проекта это значение не задают (по коду `claude_auto_memory_dirs`). Значит, подменить путь может тот, кто уже пишет в домашний каталог пользователя, либо сам пользователь неудачной настройкой.

Где именно проблема: сброс считает память всё, что лежит в папке из настройки, и не отличает заметки автопамяти от чужих `.md`, а симлинки не останавливают обход.

## Что меняем

- Удаляем только то, что `discover_memories` признаёт заметками автопамяти Claude, то есть тот же список, который показывает UI.
- Обход не идёт по симлинкам: проверка через `symlink_metadata`; симлинк удаляем как ссылку или пропускаем, но цель не трогаем.
- Отказываем, если папка из `autoMemoryDirectory` равна домашнему каталогу, корню проекта или лежит выше них.
- Тест рядом с `create_promote_delete_and_reset_roundtrip`: временная папка с `a/b.md`, симлинк на папку снаружи, чужой `.md` рядом с заметками.

## Не меняется

- Сброс для Codex и Hermes.
- Папки `~/.claude/projects/<ключ>/memory`: их сброс остаётся как сейчас, но через тот же отбор заметок.
- Формат заметок и логика их показа в UI.
- Уровень доверия команды (`trust = always`) без отдельного решения мейнтейнера.

## Критерий проверки

Не измеряли, тесты не писали и не гоняли. Нужны:

- `autoMemoryDirectory` указывает на папку с `a/b.md`, посторонним `notes.md` и симлинком на папку вне её. После сброса удалены только заметки автопамяти, цель симлинка цела.
- `autoMemoryDirectory` равен `$HOME`: сброс возвращает ошибку и ничего не удаляет.
- Существующий круговой тест create, promote, delete, reset проходит.

## Открытые вопросы

- Какие именно файлы `discover_memories` считает заметками автопамяти Claude, и совпадает ли это с тем, что Claude Code реально пишет в `autoMemoryDirectory`: не проверяли.
- Нужен ли подтверждающий диалог с числом файлов перед сбросом: решение мейнтейнера, это меняет поведение UI.
- Кто ещё может вызвать `agent_memory_reset_provider` без доверия к проекту (плагины, MCP): не проверяли.
- Windows (junction вместо симлинков): не смотрели.

## Решение

- Решение: берём.
- Оценка: приоритет P2, сложность S. Приоритет по условиям срабатывания: путь задаёт только тот, кто пишет в `~/.claude/settings.json`, то есть сам пользователь или уже скомпрометированный профиль, а не любой проект или реестр. Главный реальный сценарий — случайная потеря заметок при неудачной настройке. Это оценка, не измерение.
- Безопасность: потеря данных через симлинки и расширение области удаления относятся к security-adjacent. Issue лучше открывать приватно (security advisory), а не в публичном трекере; сами ничего не публикуем.
- Зависимости: `ide-agent/src/memory.rs`. Тот же файл правит пункт 13m-4 из `review-mcp-minor-fixes` (запись `AGENTS.md`), порядок любой, конфликты правок возможны.

## Текст для GitHub issue

Title: "Reset memory" for Claude deletes every `.md` under the configured `autoMemoryDirectory`, following directory symlinks

### Summary

`reset_provider_memory("claude")` deletes all `*.md` files up to two levels deep in the directory named by `autoMemoryDirectory` in `~/.claude/settings.json`, without checking that they are auto-memory notes, and descends into symlinked directories. Found by static review of main; not reproduced.

### Mechanism

1. `~/.claude/settings.json` sets `autoMemoryDirectory` to an absolute or `~/…` path.
2. The user presses Reset for Claude. `agent_memory_reset_provider` is `trust = always` (`crates/ide-host/src/ops/agent.rs:2395-2396`) and calls `reset_provider_memory` (`crates/ide-agent/src/memory.rs:786`).
3. `claude_auto_memory_dirs` (`memory.rs:898`) accepts the configured path if it is an existing directory.
4. `markdown_files(dir, 2)` returns every `*.md` and each one is passed to `remove_file`.
5. `files_matching_suffix` (`memory.rs:1312`) uses `path.is_dir()`, which follows symlinks, so `.md` files behind a symlinked subdirectory are deleted too.

### Expected vs actual

- Expected: Reset removes only the auto-memory notes the UI lists, never follows symlinks, and refuses a directory that is `$HOME` or a project root (or above).
- Actual: any `.md` within two levels of the configured directory is removed, including targets reached through symlinks.

### Proposed fix

- Delete only entries recognised by `discover_memories`.
- Use `symlink_metadata` and do not descend into symlinks.
- Refuse a directory equal to or above `$HOME` or a project root.

### How to verify

Not measured and no test written yet. Proposed unit test next to `create_promote_delete_and_reset_roundtrip`: a temp `autoMemoryDirectory` with `a/b.md`, an unrelated `notes.md` and a symlink to a directory outside it; after Reset only the memory notes are gone and the symlink target is intact. Second case: `autoMemoryDirectory = $HOME` returns an error.
