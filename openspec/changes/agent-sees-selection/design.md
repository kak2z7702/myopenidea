## Как выделение доходит до агента сейчас

Есть два пути. Оба работают только с основным выделением.

**Путь через MCP (агент спрашивает сам).**

1. Фронтенд снимает состояние редактора. `src/features/mcp/index.ts`, функция `report()` (около строки 51): с дебаунсом 300 мс берёт `activeEditor()`, `selection.main` и текст выделения, обрезанный до 65536 UTF-16 единиц без пометки об обрезке.
2. Снимок уходит в бэкенд командой `mcp_set_focused_editor` и хранится по окнам: `crates/ide-host/src/mcp/reports.rs`, структура `FocusedEditor { path, selection: Range, selected_text }` (строка 19).
3. Агент получает встроенный MCP-сервер `OpenIDEA`: `crates/ide-agent/src/lib.rs`, `stdio_mcp_servers` (строка 7798), корень — `project_root` задачи.
4. Агент вызывает `get_current_file`: `crates/ide-host/src/mcp/editors.rs:74`. Ответ: `filePath`, `selectedText`, `selection` (строки и колонки с 1). Тест: `crates/ide-host/tests/integration/mcp.rs`, около строки 291.

**Путь через сообщение (пользователь прикладывает сам).**

1. «Send to Agent» (`agents.sendToAgent`, `src/features/agents/index.ts:459`) вызывает `sendSelection()` (`src/features/agents/references.ts:8`). Тот добавляет в поле ввода `@файл:строки` через `addReferences` (`store.ts:2405`).
2. `toPrompt` (`composerModel.ts:643`) собирает `AgentPrompt { text, files, images }` (`crates/ide-agent/src/model.rs:463`). Диапазона в `files` нет, он только в тексте.
3. `blocks()` (`crates/ide-agent/src/lib.rs:7230`) делает из файла блок `resource` с текстом всего файла с диска (если агент поддерживает `embeddedContext`, файл до `MAX_EMBED` = 256 КиБ, `embeddable`, строка 7270) или `resource_link`.
4. Нативные адаптеры переводят блок дальше: Claude — `<context ref="uri">` (`native/claude/mod.rs:1544`), Codex — `<file path="…">` (`native/codex/translate.rs:412`), Copilot — вложение-файл без текста блока (`native/copilot/mod.rs:1315`).

## Где теряется выделение

По умолчанию сессия агента открывается вкладкой редактора (`sessionLocation`, `src/features/agents/store.ts:386`). Активный редактор следует за активной вкладкой активной панели (`src/editor/core/controller.ts:645–649`), и для вкладки агента он становится `null`. Тогда `report()` отправляет пустой снимок, `get_current_file` отвечает `{}`, а `sendSelection()` возвращает `false`. Это вывод из кода, в приложении не проверялось.

Исправление этой части — в change `agent-sees-open-file`: поле `lastText` в `EditorRegistry` и функция `contextEditor()` = `active ?? lastText` в `src/editor/api.ts`; `report()` берёт `contextEditor()` и шлёт `visible`, а `FocusedEditor` получает `visible: bool`. Здесь считаем это готовым. Этот change берёт выделение из `contextEditor()` и своего признака активности не вводит.

## Решение

### 1. Снимок выделения (фронтенд, общая функция)

Новая функция `selectionSnapshot(handle)` рядом с `references.ts`. Её используют и `report()`, и чип, и «Send to Agent», чтобы правила были одни:

- Все диапазоны `state.selection.ranges`, основной — `selection.mainIndex`. Прямоугольное выделение в CodeMirror — это несколько диапазонов, отдельной обработки не нужно.
- Координаты: 0-based строки и UTF-16 колонки, конец не включён (соглашение IPC проекта).
- Лимиты: 20 диапазонов, 65536 UTF-16 единиц на диапазон, 256 КиБ всего. При обрезке `truncated: true`, диапазоны остаются полными. Суррогатная пара на границе не режется (как сейчас в `report()`).
- `dirty` — из модели документа редактора.
- Виртуальные документы (`isVirtualUri`) и ячейки ноутбука (`focusedCellEditor()`): текст с подписью, без file-URI. Это открытый вопрос 2 в части путей.

### 2. Снимок для MCP (`crates/ide-host`)

`FocusedEditor` в `reports.rs` получает поля с `#[serde(default)]`: `selections: Vec<SelectionPart>` (`range: Range`, `text: String`), `primary: usize`, `truncated: bool`, `dirty: bool`. Поля `selection` и `selected_text` остаются и описывают основной диапазон.

`current_file` в `editors.rs` добавляет в ответ `selections` (строки и колонки с 1, у каждого `text`), `truncated`, `isDirty` (`visible` добавляет `agent-sees-open-file`). Описание инструмента дополняем: выделение последнего текстового редактора, даже если пользователь сейчас в чате агента. Документация: `docs/en/guide/mcp.mdx` и `docs/zh/guide/mcp.mdx`.

### 3. Выделение в промпте (`crates/ide-agent`)

`agent-sees-open-file` добавляет в `AgentPrompt` поле `editor: Option<EditorContext>` (`path`, `visible`, `dirty`) и блок `<ide-context>` в `blocks()`. Выделение можно было бы положить туда опциональным полем, но Send to Agent закрепляет выделение даже при выключенном `agents.includeOpenFile`, и выделений может быть больше одного файла в будущем. Поэтому `AgentPrompt` получает отдельное поле:

```rust
#[serde(default, skip_serializing_if = "Vec::is_empty")]
#[specta(optional)]
pub selections: Vec<PromptSelection>,

pub struct PromptSelection {
    pub path: IpcPath,
    pub ranges: Vec<Range>,
    pub text: String,
    pub truncated: bool,
    pub dirty: bool,
}
```

`blocks()` добавляет на каждое выделение один блок после текста сообщения:

- Агент поддерживает `embeddedContext`: `{"type":"resource","resource":{"uri":"file:///…/a.rs#L12C3-L18C7","text":"…"},"_meta":{"openidea":{"selection":{"path":"src/a.rs","ranges":[…],"truncated":false,"dirty":true}}}}`.
- Не поддерживает: текстовый блок «Выделено в src/a.rs:12:3–18:7 (не сохранено)» и код в огороженном блоке.

Нативные адаптеры получают ветку для блока с `_meta.openidea.selection` до общей обработки `resource`:

- Claude (`native/claude/mod.rs:1544`): `<selection ref="src/a.rs:12:3-18:7" dirty="true">…</selection>` в контексте.
- Codex (`native/codex/translate.rs:412`): то же с атрибутом `path`; `uri_path` фрагмент `#L…` не понимает, поэтому путь берём из `_meta`.
- Copilot (`native/copilot/mod.rs:1315`): сейчас текст блока теряется. Вариант — передать текстом; если SDK Copilot принимает вложение-выделение, использовать его. Открытый вопрос 3.

История (`crates/ide-agent/src/timeline.rs`, около строки 422) по `_meta.openidea.selection` рисует чип, а не вставляет текст выделения в сообщение пользователя.

### 4. Чип в поле ввода (`src/features/agents`)

- `ComposerDraft` получает `selection?: { snapshot, pinned: boolean, dismissed: boolean }`.
- Пока чип не закреплён, он обновляется подпиской на `onEditorEvent` последнего текстового редактора. `dismissed` сбрасывается, когда выделение меняется.
- `toPrompt` (`composerModel.ts:643`) кладёт снимок в `AgentPrompt.selections`, если чип не убран и (`agents.attachSelection` или `pinned`). Снимок берётся в момент отправки; сообщение в очереди несёт его без пересъёма.
- «Send to Agent»: `sendSelection()` делает то же, что сейчас, и закрепляет чип (`pinned: true`) со снимком.
- Окно задачи (`taskWindows.ts`, `taskWindowRouting.ts`): снимок приходит из окна проекта тем же путём, которым сейчас туда доходит «Send to Agent».
- Вид чипа — по образцу `ReferenceChip.tsx`, с крестиком; нажатие открывает файл и ставит выделение.
- Тексты интерфейса: `src/platform/locales/text/en.json` и `zh.json`.

### 5. Настройка (`crates/ide-core`)

`AgentSettings` (`crates/ide-core/src/settings.rs:95`) получает `attach_selection: bool`, в JSON `agents.attachSelection`, по умолчанию `true`. Переключатель в Settings › Agents. `src/bindings.ts` пересобираем через `pnpm gen:bindings`.

## Почему так

- Снимок в момент отправки, а не ссылка на строки: агент видит то, что видел пользователь, даже в несохранённом файле и в worktree, где содержимое может отличаться.
- Отдельный блок в промпте, а не текст в сообщении: агенту понятно, где вопрос, а где контекст, а история показывает чип.
- Видимый чип вместо тихой отправки: пользователь видит, что уходит агенту. Это важно для секретов в коде.
- Поля `get_current_file` только добавляются, поэтому внешние MCP-клиенты не ломаются.

## Альтернативы

- Только MCP, без чипа: дёшево, но агент должен сам догадаться спросить, и пользователь не видит, что именно агент взял.
- Только `@файл:строки`: нет колонок, нет текста буфера, нет мультикурсора.
- Пушить изменения выделения работающему агенту: стандартного уведомления нет ни в ACP, ни в MCP. Отложено, см. «Вне объёма» в proposal.md.

## Риски

- Лишний контекст в каждом сообщении при автоприкреплении. Смягчение: крестик на чипе и настройка.
- Расхождение снимка и файла на диске при `dirty: true`: агент правит файл с диска. Смягчение: пометка `dirty` в блоке.

## Открытые вопросы

1. Автоприкрепление по умолчанию или только по явному действию.
2. Файл вне проектов окна и виртуальные документы: текст с абсолютным путём или подписью без ссылки, или отказ, как у «Send to Agent» сейчас.
3. Copilot: как передать выделение, чтобы текст не терялся.
4. Чип — новый элемент и меняет поведение по умолчанию; нужно решение мейнтейнера.
