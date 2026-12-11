## Как сейчас агент открывает файл

Путь один и тот же для агентов вкладки Agents и для внешних MCP-клиентов.

1. Агент получает встроенный MCP-сервер. Для сессий вкладки Agents его подключает `stdio_mcp_servers()` (`crates/ide-agent/src/lib.rs:7798`) под именем `OpenIDEA` через `--mcp-stdio` с nonce сессии. В Claude Code инструмент виден как `mcp__OpenIDEA__open_file_in_editor`.
2. Агент вызывает `open_file_in_editor`. Обработчик — `open_file_in_editor()` в `crates/ide-host/src/mcp/edit.rs:424`. Он проверяет окно (`call.needs_window()`), разрешает путь через `Call::resolve_readable` (`crates/ide-host/src/mcp/tool.rs:173`: канонизация, отказ вне корней контента и библиотек, пути внутри архивов через `!/`), проверяет, что это файл, и читает `line` и `column` (с 1, не меньше 1).
3. Обработчик отправляет окну `McpUiRequest::OpenFile { path, line, column }` (`crates/ide-core/src/event.rs:43`) через `call.ask`. Брокер `crates/ide-host/src/mcp/requests.rs` шлёт `IdeEvent::McpRequest` в окно вызова и ждёт ответа до 180 секунд. Закрытие окна или отмена вызова завершают запрос ошибкой.
4. Окно обрабатывает запрос в `handleMcpRequest` (`src/features/mcp/requests.ts:117`): `editor().openFile(path, { selection: { line: line - 1, col: (column ?? 1) - 1 }, focus: true })`, затем `mcpRespond(id, true)`.
5. Обработчик отвечает агенту строкой `[success]`.

Инструмент помечен `.write()` (`readOnlyHint: false`), поэтому в проекте без доверия его нет в списке. Подтверждения у пользователя он не спрашивает.

## Где ограничения

- Шаг 3: в событии нет конца диапазона, `focus` и `preview`.
- Шаг 4: `focus: true` зашит, вкладка всегда обычная. При этом `OpenOptions` (`src/workbench/contributions.ts:831`) уже умеет `selection` с `endLine`/`endCol`, `scroll`, `preview` и `focus`. Новая логика редактора не нужна.
- Шаг 5: агент не узнаёт, что открылось.
- Позиция за концом файла не проверяется в Rust; что делает редактор с такой позицией, не проверяли.
- Комментарий в `edit.rs:434` говорит «outside the project the user agrees first», а `resolve_readable` вне корней просто отказывает. Поправить комментарий под код, диалог не добавлять.

## Решения

### Параметры инструмента

Добавляем `endLine`, `endColumn` (integer, с 1), `focus`, `preview` (boolean). Колонки — UTF-16, конец не входит, как в ответе `get_current_file` (`crates/ide-host/src/mcp/editors.rs`). Так один формат диапазона во всех инструментах редактора, в том числе у соседних changes про открытый файл и выделение.

`endColumn` без `endLine` игнорируем (как `column` без `line` сейчас). `endLine` без `line` — ошибка.

### Проверка позиции в Rust

До запроса к окну считаем число строк: для открытого документа с несохранёнными правками — его текст, иначе файл на диске. Берём `project.text_of`, как `file_problems` в `editors.rs:103`. Ошибки:

- `endLine` без `line`;
- конец раньше начала;
- `line` больше числа строк;
- `endLine` больше числа строк плюс один (конец не входит, поэтому строка после последней допустима).

Колонки за концом строки не проверяем: редактор сам ставит курсор в конец строки. Если окажется, что не ставит, добавим проверку (см. открытые вопросы).

Для путей внутри архивов (`!/`) число строк берём тем же `text_of`; если он не умеет читать архив, проверку строк для таких путей пропускаем. Не проверяли.

### Событие окну

```rust
OpenFile {
    path: crate::IpcPath,
    line: Option<u32>,
    column: Option<u32>,
    #[serde(default)] end_line: Option<u32>,
    #[serde(default)] end_column: Option<u32>,
    #[serde(default)] focus: Option<bool>,
    #[serde(default)] preview: Option<bool>,
},
```

`#[serde(default)]` нужен для удалённой разработки: событие идёт через `openidea-server`, и окно и сервер разных сборок должны понимать друг друга. Это внутренний IPC, в спеку не идёт. После правки — `pnpm gen:bindings`.

### Открытие в окне

```ts
const { path, line, column, endLine, endColumn, focus, preview } = request;
const alreadyOpen = editor().openPaths?.().includes(path) ?? false;
await editor().openFile(path, {
  selection: line != null ? {
    line: line - 1, col: (column ?? 1) - 1,
    endLine: endLine != null ? endLine - 1 : undefined,
    endCol: endLine != null ? (endColumn ?? 1) - 1 : undefined,
  } : undefined,
  scroll: "center",
  focus: focus ?? false,
  preview: preview ?? true,
});
await respondValue(id, true, null, JSON.stringify({ alreadyOpen, preview: !alreadyOpen && (preview ?? true) }));
```

Окно отвечает через `mcpRespondWith`, как уже делает ветка `debugConfiguration`. Значение `preview` в ответе — фактическое: если файл уже был открыт в обычной вкладке, превью не создаётся. Надо проверить, что `openFile` с `preview: true` для уже открытого файла не создаёт вторую вкладку; по описанию `OpenOptions` так и должно быть, но не проверяли.

Обработчик в Rust переходит с `call.ask` на `call.ask_value`, разбирает значение и добавляет `filePath` (через `call.display`) и `selection`.

### Ответ агенту

JSON по спеке. Если решим сохранить совместимость (открытый вопрос 2), то JSON только при новых параметрах, иначе `[success]`.

### Описание инструмента

Обновить текст в `edit.rs`: диапазон, единицы колонок, что инструмент не меняет файлы, нужен, чтобы показать место пользователю, и не забирает фокус без `focus: true`.

## Что не делаем и почему

- Подтверждение перед открытием. Открытие ничего не меняет на диске и не передаёт агенту содержимое файла; пользователь отменяет его закрытием вкладки. Так и сейчас.
- Лимит открытий за ход. Превью по умолчанию и так держит одну вкладку. Если умолчания останутся прежними (вопрос 1), лимит стоит вернуть в обсуждение.
- «Следовать за агентом». Отдельный change. Ему нужно, чтобы `locations()` в `crates/ide-agent/src/timeline.rs:438` сохраняла строку: сейчас остаётся только путь (`Vec<IpcPath>`, `crates/ide-agent/src/model.rs:676`).

## Пересечения с соседними changes

- Соседние changes про открытый файл и выделение читают состояние редакторов, которое окно сообщает хосту (`crates/ide-host/src/mcp/reports.rs`, `set_focused_editor`). Этот change его не меняет.
- Выделение, которое ставит `open_file_in_editor` с диапазоном, видно через `get_current_file`. Формат диапазона держим одинаковым (с 1, UTF-16, конец не входит).

## Риски

- Внешние MCP-клиенты, которые разбирают ответ `[success]`. Снимается вопросом 2.
- Пользователи, которые привыкли, что файл от агента получает фокус. Снимается решением по вопросу 1.
- Вкладка-превью заменяет превью, которое пользователь открыл сам из Project. Это обычное поведение превью, но от агента может быть неожиданным. Смотрим при ручной проверке.

## Открытые вопросы

1. Умолчания `focus: false` и `preview: true` — решение мейнтейнера (`needs-decision`).
2. Формат ответа: всегда JSON или JSON только при новых параметрах.
3. `readOnlyHint` для инструмента и его видимость в Restricted Mode.
4. Что делает редактор с колонкой за концом строки и с позицией в пути внутри архива. Проверить до кода.
