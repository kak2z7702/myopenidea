## Как сейчас агент может узнать открытый файл

Номера строк указаны по ветке `fork-tooling`.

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

В `EditorRegistry` (`src/editor/api.ts`) добавить `lastText: TextEditorHandle | null`.

- `EditorController.setActiveSlot` обновляет `lastText`, когда `slot != null`.
- В `onTabsChanged`, когда удаляется слот, равный `lastText`, берётся активный текстовый слот другой видимой панели, иначе `null`.
- Новая функция `contextEditor()`: `active ?? lastText`.
- `activeEditor()` для действий редактора не трогаем.

Эту часть использует и change про выделение в файле. Владелец — этот change.

### 2. Снимок для MCP

`report()` в `src/features/mcp/index.ts` берёт `contextEditor()` вместо `activeEditor()` и добавляет `visible` (вкладка файла активна в своей панели). `FocusedEditor` в `reports.rs` получает поле `visible: bool` с `#[serde(default)]`. `current_file` и `open_editors` в `editors.rs` отдают `visible`. Описание `get_current_file` дополняется.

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

Поле необязательное: сохранённые сообщения, очередь и ходы `Send Later` читаются без миграции, `upgrade_entry` не меняется. Фронтенд заполняет поле в `toPrompt`/`promptOf` (`src/features/agents/store.ts`, около строки 1833) в момент нажатия «отправить». Автоматизации поле не заполняют. Привязки — `pnpm gen:bindings`.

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

- Чип в строке чипов `Composer.tsx`, тот же вид, что `ReferenceChip`, приглушённый стиль, подсказка «Агент увидит, что этот файл открыт».
- Пункт **Add Context → Открытый файл** в меню `Composer.tsx` (около строки 2097) возвращает убранный чип.
- Не показываем для виртуальных URI (`isVirtualUri`, как в `sendSelection()`), для файлов вне проектов задачи (как в `appendToComposer`), в Restricted Mode.
- Отправленное сообщение хранит поле `editor` и рисует его чипом в ленте.
- Настройка `agents.includeOpenFile`, по умолчанию `true`, в **Settings › Agents › General**.
- Тексты — в `src/platform/locales/text/en.json` и `zh.json`.

### 6. Окно для MCP

Два окна одного проекта используют один `Project` и один `AgentManager`: оба показывают все задачи, бэкенд не знает, в каком окне открыта вкладка задачи. Поэтому `McpCallerSession.task_id` окно не выбирает. `Registry::window` (`crates/ide-host/src/mcp/mod.rs`) берёт окно проекта, в котором пользователь работал последним, по `Reports::most_recently_focused_first` (порядок обновляет `mcp_set_focused_editor`). Порядок не сбрасывается, когда фокус уходит в окно другого проекта или в другое приложение; закрытое окно из порядка убирается (`forget_window`). IPC не меняется.

Сужение PR #10490 по просьбе мейнтейнера: #10475 решён в main через #10492 (`agentFallback`, `lastTextEditor()`, выделение из слота, перенос выделения в `fileMoves`). Эту часть реализации берём из main, наша (`contextEditor`, `lastTextTab`, `visible` из `slot.handle`, `selectionIfText`) из PR убрана. В PR остались: окно по последнему фокусу (`Registry::window`, `Reports::most_recently_focused_first`, без `focused_window`), поле `visible` в ответе `get_current_file` (считается как `!agent_fallback`, отдельного поля в `FocusedEditor` нет: два флага, которые должны совпадать, не нужны) и строка в `docs/{en,zh}/guide/mcp.mdx`. `activeFileVisible` и фильтр в `workspace.open-editors` не нужны: `Reports::focused` в main уже отбрасывает `agent_fallback`, активным файл за вкладкой чата не считается.

Ограничение: агент видит файл из окна, где пользователь последним работал, а не из окна своего чата. Если чат задачи открыт в одном окне проекта, а пользователь работает в другом, ответ будет про другое окно.

### 7. Что пока не сделано в сообщении

- `AgentEntry::User` не хранит `editor`. Поэтому Resume и повтор неотправленного сообщения (`AgentPrompt { text, images, ..Default }`) поле теряют, как теряют и `files`; успешный steer не показывает чип в ленте. Поле в `AgentEntry::User` добавляем вместе с чипом в ленте (задача 4.4), там же восстановление при Resume.

## Крайние случаи

- Нетекстовые редакторы: ноутбук подставляет ячейку через `_setFocusedCellEditor`, путь — путь ноутбука. Картинки не текстовые, в последний текстовый редактор не попадают.
- Несколько окон одного проекта: чип берёт редактор своего окна, MCP отвечает про окно, где пользователь работал последним (пункт 6).
- Чувствительные файлы (`.env*`): передаётся только путь. Нужен ли фильтр — открытый вопрос.
- Исходник библиотеки из jar или zip: виртуальный URI, чипа нет. Показывать ли — открытый вопрос.
- Сообщение в очереди при работающем агенте: поле хранится с сообщением, как `files`.

## Открытые вопросы

1. Чип включён по умолчанию? Нужно решение мейнтейнера (`needs-decision`).
2. Фильтр чувствительных файлов по шаблонам или без него.
3. Исходники библиотек: показывать как «library source: <имя>» или пропускать.
