## Как сейчас агент может узнать открытый файл

Описание «как было» и номера строк в нём относятся к ветке `fork-tooling` до слияния PR #10490, #10491 и #10492. Что из плана есть в `main`, а чего нет, сказано в разделах 2, 5 и 7.

Два пути. Оба работают не до конца.

### Путь 1: MCP-инструмент `get_current_file`

1. Фронтенд снимает состояние редактора. Исполнитель: `src/features/mcp/index.ts`, функция `report()`, с задержкой 300 мс после изменений реестра редакторов и событий редактора. Значения: `activeEditor()` и `openEditorPaths()` из `src/editor/api.ts`, плюс `document.hasFocus()`.
2. Снимок уходит в бэкенд командами `mcp_set_open_editors` и `mcp_set_focused_editor` (`crates/ide-host/src/mcp/reports.rs`). Там он хранится по окнам: `Reports` → `Window.editors` и `Window.focused: Option<FocusedEditor>`.
3. Задача агента получает встроенный MCP-сервер `openidea` при старте сессии: `mcp_servers_for_session` → `stdio_mcp_servers` (`crates/ide-agent/src/lib.rs`, около строк 485 и 7798). Только если сервер включён: иначе `mcp_executable_hook` пустой (`crates/ide-host/src/mcp/service.rs`). По умолчанию сервер выключен.
4. Агент вызывает `get_current_file` (`crates/ide-host/src/mcp/editors.rs`, `current_file`). Окно выбирает `Registry::window` (`crates/ide-host/src/mcp/mod.rs`, около строки 116): окно с тем же корнем проекта, сфокусированное первым.

Где ломается:

- Шаг 1. Когда активна вкладка чата агента (задачи по умолчанию открываются вкладками редактора), `EditorController.onTabsChanged` (`src/editor/core/controller.ts`, около строки 649) вызывает `setActiveSlot(null, tab)`, потому что вкладка не текстовая. `activeEditor()` возвращает `null`, `report()` шлёт `mcpSetFocusedEditor(null, …)`, и `get_current_file` отвечает `{}`. Комментарий у `EditorRegistry.active` («или последний сфокусированный, когда фокус в другом месте») верен для ухода фокуса в окно инструментов, но не для смены вкладки.
- Шаг 3. Сервер выключен по умолчанию, у большинства пользователей инструмента нет.
- Шаг 4. Окно выбирается по корню и фокусу, а не по задаче. При этом `call_from` уже знает `caller_session` по nonce сессии, а `McpNonceOwner` в `crates/ide-agent/src/lib.rs` хранит `task_id`.
- Pull-модель: агент вызывает инструмент, только если догадается.

### Путь 2: `@`-ссылки

1. `sendSelection()` в `src/features/agents/references.ts` добавляет активный файл как `@`-ссылку через `addReferences` (`src/features/agents/store.ts`).
2. Ссылки становятся `AgentPrompt.files` (`crates/ide-agent/src/model.rs`, около строки 463).
3. `blocks()` (`crates/ide-agent/src/lib.rs`, около строки 7230) делает из них ACP-блоки `resource` (файл до `MAX_EMBED` = 256 КБ встраивается целиком) или `resource_link`.
4. Нативные адаптеры понимают эти блоки: `user_message` в `native/claude/mod.rs` (около строки 1536) кладёт текст в `<context ref=…>`, аналогично `native/codex/translate.rs` и `native/copilot/mod.rs`.

Работает надёжно, но вручную. Если прикладывать активный файл в `files` каждый раз, это дорого по токенам: файл встраивается целиком.

## Решение

### 1. Последний текстовый редактор

В `main` (PR #10492) есть `lastTextEditor()` в `EditorController` (`src/editor/core/controller.ts`, поле `lastTextTabId`) и в сервисе редактора (`src/workbench/contributions/editor.ts`). Его используют MCP-снимок и чип в поле ввода. Наших `lastText` в `EditorRegistry` и `contextEditor()` в `main` нет. `activeEditor()` для действий редактора не меняется.

### 2. Снимок для MCP

`report()` в `src/features/mcp/index.ts`, когда активна вкладка чата, берёт `lastTextEditor()` из `main` (PR #10492) и помечает снимок `agentFallback`. `FocusedEditor` в `reports.rs` хранит `agent_fallback`. `current_file` в `editors.rs` отдаёт `visible: !agent_fallback`; `Reports::focused` отбрасывает такой снимок, поэтому `activeFilePath` у `get_all_open_file_paths` пуст, пока файл за вкладкой чата. Описание `get_current_file` дополнено.

### 3. Поле сообщения

```rust
// crates/ide-agent/src/model.rs
pub struct EditorContext {
    pub path: IpcPath,
    pub visible: bool,
    pub dirty: bool,
}

pub struct AgentPrompt {
    // ...
    #[serde(default, skip_serializing_if = "Option::is_none")]
    #[specta(optional)]
    pub editor: Option<EditorContext>,
}
```

Почему не ещё один элемент `files`: `files` означает «учти содержимое» и встраивает до 256 КБ. Открытый файл — подсказка о месте, содержимое агент дочитает сам.

Поле необязательное: сохранённые сообщения, очередь и ходы `Send Later` читаются без миграции, `upgrade_entry` не меняется. Фронтенд заполняет поле в `outgoingPrompt` (`src/features/agents/store.ts`) через `editorContext(key)` (`src/features/agents/composerContext.ts`) в момент отправки: поле получает только сообщение с показанным чипом. Автоматизации поле не заполняют (`editor: None` в `crates/ide-host/src/mcp/automations.rs`), отложенные ходы бэкенд отбрасывает (`Task::editor_note`). Привязки — `pnpm gen:bindings`.

### 4. Блок для агента

В `blocks()` после текста сообщения один текстовый блок:

```text
<ide-context>
The user has src/parser/lexer.rs open in the editor (unsaved changes).
</ide-context>
```

- Путь относительно `cwd` задачи. Для worktree путь пересчитывается от корня проекта к корню worktree, по логике `referenceOf` (`src/features/agents/composerModel.ts`). Если файла в worktree нет — путь от корня проекта и «(in the main checkout)».
- Блок помечен `_meta.openidea.editorContext = true`.
- Нативные адаптеры передают его как обычный текст. Агенты только по ACP получают текстовый блок.
- Удалённые задачи встроенный MCP-сервер не получают (так в upstream `main`), но блок в сообщении работает и у них.
- Стоимость — около 20–30 токенов на сообщение. Дедупликации между сообщениями нет.

### 5. Чип в поле ввода

В `main` (PR #10491):

- Чип в строке чипов `Composer.tsx` (`FileChip`), подсказка — путь относительно проекта, кнопка удаления с `aria-label` «Remove Open File», Backspace в пустом поле тоже убирает чип.
- Файл берёт `src/features/agents/composerContext.ts`: активный редактор, а при активной вкладке чата, главной или сравнения — `lastTextEditor()`.
- Не показываем для виртуальных URI (`isVirtualUri`), для файлов вне проектов (`referenceOf` не даёт пути), для задач-автоматизаций и редакторов сообщений (`edit:`), для сообщений, начинающихся с `!` или слэш-команды.
- Убранный чип хранится в черновике (`removedEditor`) и после отправки остаётся убранным, пока не сменится файл.
- Тексты: «Remove Open File» в `en.json` и `zh.json`.

Нет в `main`:

- пункт **Add Context → Открытый файл**, возвращающий чип;
- скрытие чипа, когда файл уже есть среди `@`-ссылок;
- чип открытого файла в отправленном сообщении в ленте;
- настройка `agents.includeOpenFile`: мейнтейнер включил чип по умолчанию, выключателя нет; отключить можно только убрав чип в каждом сообщении.

Эти пункты берём только по запросу мейнтейнера. Restricted Mode и раздел в руководстве — в `agent-open-file-followups`. Спека описывает только то, что есть в `main`.

### 6. Окно для MCP

Два окна одного проекта используют один `Project` и один `AgentManager`: оба показывают все задачи, бэкенд не знает, в каком окне открыта вкладка задачи. Поэтому `McpCallerSession.task_id` окно не выбирает. `Registry::window` (`crates/ide-host/src/mcp/mod.rs`) берёт окно проекта, в котором пользователь работал последним, по `Reports::most_recently_focused_first` (порядок обновляет `mcp_set_focused_editor`). Порядок не сбрасывается, когда фокус уходит в окно другого проекта или в другое приложение; закрытое окно из порядка убирается (`forget_window`). IPC не меняется.

Реализовано в `main` (PR #10490, #10492): окно по последнему фокусу (`Registry::window`, `Reports::most_recently_focused_first`), поле `visible` в ответе `get_current_file` (считается как `!agent_fallback`, отдельного поля в `FocusedEditor` нет: два флага, которые должны совпадать, не нужны) и строка в `docs/{en,zh}/guide/mcp.mdx`. `activeFileVisible` и фильтр в `workspace.open-editors` не нужны: `Reports::focused` отбрасывает `agent_fallback`, активным файл за вкладкой чата не считается.

Ограничение: агент видит файл из окна, где пользователь последним работал, а не из окна своего чата. Если чат задачи открыт в одном окне проекта, а пользователь работает в другом, ответ будет про другое окно.

### 7. Что не вошло

- Resume и повтор неотправленного сообщения теряют `editor`: `AgentEntry::User` поля не хранит (`crates/ide-agent/src/lib.rs`, места с `AgentPrompt { text, images, ..Default::default() }`). Как и `files`. Берёт `agent-open-file-followups`.
- Что бэкенд проверяет сам, чтобы не полагаться на фронтенд: путь в блоке экранируется (`<`, `>`, `&`, управляющие символы), блок не добавляется к слэш-команде (по первому слову, а не по любому `/`), файл вне корней задачи (`cwd`, `project_root`, `workspace_roots`) не отправляется, наличие файла в worktree проверяется `is_file()` в `spawn_blocking`; у старой задачи без `project_root` запасной корень — корень проекта.
- Решение мейнтейнера (#10493): чип включён по умолчанию, без выключателя, без чипа в ленте и без **Add Context**.

## Крайние случаи

- Нетекстовые редакторы: ноутбук подставляет ячейку через `_setFocusedCellEditor`, путь — путь ноутбука. Картинки не текстовые, в последний текстовый редактор не попадают.
- Несколько окон одного проекта: чип берёт редактор своего окна, MCP отвечает про окно, где пользователь работал последним (пункт 6).
- Чувствительные файлы (`.env*`): передаётся только путь. Нужен ли фильтр — открытый вопрос.
- Исходник библиотеки из jar или zip: виртуальный URI, чипа нет. Показывать ли — открытый вопрос.
- Сообщение в очереди при работающем агенте: поле хранится с сообщением, как `files`.

## Открытые вопросы

1. Решено: чип включён по умолчанию (#10493, PR #10491), выключателя нет.
2. Фильтр чувствительных файлов по шаблонам или без него.
3. Исходники библиотек: показывать как «library source: <имя>» или пропускать.
