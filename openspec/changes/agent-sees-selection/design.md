## Как выделение доходит до агента в `main`

Сверено с `l0ng-ai/openidea` `main`, коммит `8ca9599a9` от 2026-12-30. Номера строк — по нему.

**Через MCP (агент спрашивает сам).**

1. `report()` в `src/features/mcp/index.ts` (около строк 50–95) берёт `activeEditor()`, а когда активна вкладка задачи — `lastTextEditor()` контроллера (`src/editor/core/controller.ts:3015`, #10492). Из выделения берёт только `selection.main`, текст режет на 65536 UTF-16 единицах без пометки.
2. Снимок уходит командой `mcp_set_focused_editor` в `FocusedEditor { path, selection, selected_text, agent_fallback }` (`crates/ide-host/src/mcp/reports.rs:19`).
3. `current_file` (`crates/ide-host/src/mcp/editors.rs:75`) отвечает `filePath`, `visible` (= `!agent_fallback`), `selectedText`, `selection`. Тесты: `crates/ide-host/tests/integration/mcp.rs`, около строк 297–341.
4. Встроенный MCP-сервер по умолчанию выключен, поэтому этот путь есть не у всех.

**Через сообщение.**

1. «Send to Agent» (`agents.sendToAgent`, `src/features/agents/index.ts:806`) и кнопка у выделения (`selectionButton.ts`, #12968, настройка `editor.appearance.agentSelectionButton`) вызывают `sendSelection()` (`references.ts:29`). Файл проекта уходит ссылкой `@файл:строки` через `addReferences` (`store.ts:3315`). Код библиотеки или виртуального документа — текстом с подписью через `addSnippet` (`store.ts:3333`). Файл вне проектов окна прикладывается целиком через `attachOutsideFile` (`store.ts:3344`).
2. Чип открытого файла: `useComposerEditorPath()` и `editorContext()` в `composerContext.ts`, показ в `Composer.tsx:436` при `agents.attachOpenFile`. Чип скрыт, если в черновике есть ссылка со строками на тот же файл (`hasLineReference`, `composerModel.ts:841`, #13771), а также для виртуальных документов, файлов вне проектов, `!`-команд, слэш-команд и автоматизаций.
3. Перед отправкой несохранённые документы сохраняются (`store.ts`, около строки 2199, #11924).
4. `toPrompt` (`composerModel.ts:850`) собирает `AgentPrompt { text, files, images }`, поле `editor` заполняется из `editorContext()` (`crates/ide-agent/src/model.rs:656`, `EditorContext` — строка 682).
5. `blocks()` (`crates/ide-agent/src/lib.rs:14017`): текст сообщения, затем `<ide-context>` с открытым файлом, затем файлы — `resource` с текстом (до `MAX_EMBED` = 32 КиБ, строка 288) или `resource_link`.
6. Адаптеры: Claude переводит `resource` в контекст (`native/claude/mod.rs:2060`), Codex — в `<file>` (`native/codex/translate.rs:564`), Copilot — во вложение-файл без текста (`native/copilot/mod.rs:2322`), текстовые блоки Copilot передаёт как есть.

## Чего не хватает

- Выделение уходит агенту, только если пользователь сам нажал «Send to Agent» или кнопку.
- Нигде нет колонок и мультикурсора: и `sendSelection()`, и `report()` берут `selection.main`.
- Обрезка текста в MCP не помечена.

## Решение

### 1. Снимок выделения (фронтенд, общая функция)

Новая функция `selectionSnapshot(editor)` рядом с `references.ts`. Её используют `report()` и чип, чтобы правила были одни:

- Редактор — тот же, что у открытого файла: `activeEditor()` или `lastTextEditor()`, как в `editorPath()` (`composerContext.ts`).
- Все диапазоны `state.selection.ranges`, основной — `selection.mainIndex`. Прямоугольное выделение в CodeMirror — это несколько диапазонов.
- Координаты: 0-based строки и UTF-16 колонки, конец не включён (соглашение IPC проекта).
- Лимиты для сообщения: 20 диапазонов, 32 КиБ текста всего (как `MAX_EMBED`). Для MCP: 65536 UTF-16 единиц на диапазон, как сейчас. При обрезке `truncated: true`, диапазоны остаются полными. Суррогатная пара на границе не режется.
- `dirty` — из `useDocMeta`, как у чипа открытого файла. Нужен только MCP: перед отправкой сообщения документ сохраняется.
- Код библиотеки и виртуальный документ (`isVirtualUri`): подпись как в `sendSelection()` (`virtualContainer › virtualName`), без file-URI.

### 2. Снимок для MCP (`crates/ide-host`)

`FocusedEditor` получает поля с `#[serde(default)]`: `selections: Vec<SelectionPart>` (`range: Range`, `text: String`), `primary: usize`, `truncated: bool`, `dirty: bool`. Поля `selection` и `selected_text` остаются и описывают основной диапазон.

`current_file` добавляет в ответ `selections` (строки и колонки с 1, у каждого `text`), `truncated`, `isDirty`. Описание инструмента дополняем. Документация: `docs/en/guide/mcp.mdx` и `docs/zh/guide/mcp.mdx`.

### 3. Выделение в промпте (`crates/ide-agent`)

`AgentPrompt` получает поле:

```rust
#[serde(default, skip_serializing_if = "Vec::is_empty")]
#[specta(optional)]
pub selections: Vec<PromptSelection>,

pub struct PromptSelection {
    pub path: IpcPath,      // или подпись для кода библиотеки
    pub ranges: Vec<Range>,
    pub text: String,
    pub truncated: bool,
}
```

Отдельно от `EditorContext`: выделение прикладывается и при выключенном `agents.attachOpenFile`, и у кода библиотеки нет пути на диске.

`blocks()` добавляет на каждое выделение текстовый блок после `<ide-context>`:

```text
<ide-selection path="src/a.rs" ranges="12:3-18:7" truncated="false">
…код…
</ide-selection>
```

с `_meta.openidea.selection` (путь, диапазоны, `truncated`). Путь считается так же, как в `editor_context_text()` (`lib.rs:14140`): относительно папки задачи, для worktree — внутри worktree. Атрибуты и путь экранируются так же, как там.

Текстовый блок, а не `resource`: Copilot теряет текст `resource` с file-URI (`native/copilot/mod.rs:2322`), а текстовые блоки все адаптеры передают как есть. Отдельных веток в адаптерах не нужно.

`prompt_selections()` по образцу `prompt_editor()` (`lib.rs:14124`) отбрасывает выделение для слэш-команд и путей с `..`.

Лента: запись `AgentEntry::User` (`model.rs:997`) хранит текст и имена вложений, блоков промпта в ней нет. Она получает необязательное поле `selections` (путь или подпись и диапазоны, без текста, `#[serde(default)]`, старые журналы читаются). По нему лента рисует чип, текст выделения в сообщение пользователя не попадает.

Возобновление задачи после обрыва собирает prompt из `AgentEntry::User` заново (`lib.rs:4732`, `:4796`, `:4860`, `:5096`) и теряет `editor`; это change `agent-open-file-followups`. Текст выделения при этом тоже теряется, остаются только диапазоны из записи. Чинить вместе с ним, здесь не дублируем.

### 4. Чип в поле ввода (`src/features/agents`)

- Хук `useComposerSelection()` рядом с `useComposerEditorPath()` в `composerContext.ts`, подписка на изменения выделения открытого файла.
- `ComposerDraft` получает `removedSelection?: { path, key }`: крестик убирает выделение до его изменения, по образцу `removedEditor`.
- Чип не показывается, если `hasLineReference(draft, file)`, если файл вне проектов окна (`refOf` вернул `null`) и в тех же случаях, что чип открытого файла.
- Пока виден чип выделения, чип открытого файла того же файла скрыт; `editorContext()` при этом всё равно передаёт открытый файл.
- `toPrompt` кладёт снимок в `AgentPrompt.selections`, если чип показан и (`agents.attachSelection` или пользователь нажал на чип). Снимок берётся в момент отправки; сообщение в очереди несёт его без пересъёма.
- Вид чипа — по образцу `ReferenceChip.tsx`, с крестиком; нажатие открывает файл и ставит выделение.
- Тексты интерфейса: все файлы `src/platform/locales/text/`.

### 5. Настройка

`AgentSettings` (`crates/ide-core/src/settings.rs:108`) получает `attach_selection: bool`, в JSON `agents.attachSelection`, по умолчанию `true`, рядом с `attach_open_file` (строка 165). Фронтенд: `src/platform/agentSettings.ts`, `src/platform/clientSettings.ts`, `src/features/settings/model/schema.ts`, переключатель в `src/features/settings/pages/tools.tsx` рядом с `agents.attachOpenFile`. `src/bindings.ts` пересобираем через `pnpm gen:bindings`. Документация: раздел «Context from the editor» в `docs/en/guide/agents.mdx` и `docs/zh/guide/agents.mdx`.

## Почему так

- Снимок в момент отправки, а не ссылка на строки: агент видит то, что выделил пользователь, с колонками и всеми курсорами, и не тратит ход на чтение файла.
- Отдельный блок после сообщения, как `<ide-context>`: агенту понятно, где вопрос, а где контекст, а лента показывает чип.
- Видимый чип вместо тихой отправки: пользователь видит, что уходит агенту. Это важно для секретов в коде.
- Поля `get_current_file` только добавляются, поэтому внешние MCP-клиенты не ломаются.

## Альтернативы

- Только MCP, без чипа: дёшево, но встроенный MCP-сервер по умолчанию выключен, и агент должен сам догадаться спросить.
- Только «Send to Agent» и кнопка у выделения: уже есть, но требуют действия, теряют колонки и мультикурсор.
- Выделение внутри `EditorContext`: не работает при выключенном `agents.attachOpenFile` и для кода библиотеки.
- Пушить изменения выделения работающему агенту: стандартного уведомления нет ни в ACP, ни в MCP.

## Риски

- Лишний контекст в каждом сообщении при автоприкреплении. Смягчение: крестик на чипе, настройка, лимит 32 КиБ.
- Мейнтейнер уже убирал автоматическую передачу открытого файла (#10650) и вернул её с выключателем (#11331). Без его решения по issue change не берём в работу.

## Открытые вопросы

1. Решение мейнтейнера: issue с меткой `planned` до начала работы (CONTRIBUTING.md).
