Смержено в upstream/main в #10555 (`daece3238`) в упрощённом мейнтейнером виде; ниже отмечено то, что есть в main, с файлом. Умолчание `focus` изменил мейнтейнер.

Имена тестов ниже — предлагаемые. Тесты Rust живут в `crates/ide-host/tests/integration/mcp.rs`; окно в них изображают, читая `h.request_in("main")` и отвечая `h.host.mcp_requests.answer_with(...)` (образец — `config_run_window`).

## 1. Событие окну (crate ide-core)

- [x] 1.1 Добавить в `McpUiRequest::OpenFile` (`crates/ide-core/src/event.rs`) поля `end_line`, `end_column`, `focus`, `preview` с `#[serde(default)]`. Проверка: `cargo nextest run -p ide-core` → проходит, включая новый тест в `mod tests` файла `event.rs` на разбор `{"type":"openFile","path":…,"line":1,"column":1}` без новых полей.
- [x] 1.2 Пересобрать привязки. Проверка: `pnpm gen:bindings`, затем `git diff --stat src/bindings.ts` → изменения только в `McpUiRequest`.

## 2. Инструмент (crate ide-host)

- [x] 2.1 Добавить `opt_bool` рядом с `opt_i64` в `crates/ide-host/src/mcp/tool.rs`. Проверка: `cargo check -p ide-host` → без ошибок.
- [x] 2.2 Принять `endLine`, `endColumn`, `focus`, `preview` в `open_file_in_editor` (`crates/ide-host/src/mcp/edit.rs`), добавить их в `.param(...)` и передать в событие. Проверка: `cargo nextest run -p ide-host -E 'test(open_file_in_editor)'` → тест `open_file_in_editor_passes_range_focus_and_preview` проходит.
- [x] 2.3 Проверять позицию до запроса к окну (`crates/ide-host/src/mcp/edit.rs`): только если передан `line` и один из `endLine`, `focus`, `preview`; ошибки — `endLine` без `line`, `endColumn` без `endLine`, конец раньше начала, строка за концом файла; число строк по тексту открытого буфера, иначе по диску; файл без текста не проверяется. Проверка: `cargo nextest run -p ide-host -E 'test(open_file_in_editor)'` → тест `open_file_in_editor_rejects_bad_positions_without_asking` проходит, в `h.events` нет `McpRequest`.
- [x] 2.4 Перейти на `ask_value` (`edit.rs`): ответ `[success]` без `endLine`, `focus`, `preview`, иначе JSON с `filePath`, `alreadyOpen`, `preview`, `selection`; без значения от окна `alreadyOpen` и `preview` опустить. Проверка: `cargo nextest run -p ide-host -E 'test(open_file_in_editor)'` → тесты `open_file_in_editor_answers_json_with_new_parameters` и `open_file_in_editor_keeps_success_for_old_calls` проходят.
- [x] 2.5 Старые вызовы не сломаны. Проверка: `cargo nextest run -p ide-host -E 'test(tools_that_need_a_window_refuse_in_a_background_project_before_asking) | test(restricted_projects_have_only_read_tools_and_remote_projects_explain_the_limitation)'` и тест `rpc.rs` с вызовом `open_file_in_editor` (`line` 674, ищите по имени инструмента) → проходят без правок.
- [x] 2.6 Обновить описание (`edit.rs`; тест в `crates/ide-host/tests/integration/mcp.rs`) инструмента (`edit.rs`): диапазон, единицы колонок, `focus`, `preview` и подсказка агенту (несколько мест — ссылки в тексте, одно место сразу — инструмент, после открытия сказать пользователю, что открыто). Проверка: `cargo nextest run -p ide-host -E 'test(open_file_in_editor_description)'` → тест `open_file_in_editor_description_guides_the_agent` читает `tools/list` через `Registry::tools` и находит в описании подсказку и в схеме четыре новых параметра.
- [x] 2.7 Поправить комментарий про пути вне проекта (`edit.rs:434`) и прогнать crate целиком. Проверка: `cargo nextest run -p ide-host` → проходит; `cargo fmt --all --check` и `cargo clippy -p ide-host --all-targets -- -D warnings` → без замечаний.

## 3. Окно (src/features/mcp)

- [x] 3.1 В ветке открытия файла `handleMcpRequest` (`src/features/mcp/requests.ts`) передавать в `openFile` диапазон, `scroll: "center"`, `focus: focus ?? !(фокус в панели или вкладке агента)`, `side: true` при фокусе во вкладке агента, `preview: preview ?? false`. Проверка: `pnpm vitest run src/features/mcp/requests.test.tsx` → тест «opens a file with zero-based UTF-16 coordinates and reports errors» обновлён под новый набор опций, новые тесты на диапазон (`endLine`/`endColumn` в 0-based) и на `focus: false`, `preview: true` проходят.
- [x] 3.2 Отвечать через `respondValue` (`requests.ts`) JSON `{ alreadyOpen, preview, selection }`, где `selection` берётся из `lastTextEditor()` после открытия, а `alreadyOpen` берётся из `openPaths()` до открытия, а `preview` — из `activeInput({ previewOnly: true })` после. Расширить мок `editorService()` в тесте полями `openPaths` и `activeInput`. Проверка: `pnpm vitest run src/features/mcp/requests.test.tsx` → тесты на ответ (файл уже открыт, превью выключено в настройках) и на ошибку `openFile` проходят.
- [x] 3.3 Общие проверки фронтенда. Проверка: `pnpm typecheck`, `pnpm lint`, `pnpm format:check`, `pnpm knip` → без ошибок; `pnpm test` проходит (долго, несколько минут).

## 4. Документация

- [x] 4.1 Описать (в main — один пункт списка заметок) новые параметры, ответ и то, что `focus` управляет только фокусом клавиатуры, в `docs/en/guide/mcp.mdx` (раздел `## Tools`, строка таблицы «Editors», и список заметок после неё рядом с абзацем про `visible`, строка 111). Проверка: `git diff --stat docs/en` показывает только `mcp.mdx`.
- [x] 4.2 То же в `docs/zh/guide/mcp.mdx` (строки 91 и 114). Проверка: `git diff --stat docs/zh` показывает только `mcp.mdx`; `cd docs && npx mint broken-links` → без новых ошибок (если команда доступна, иначе `npx mint dev` открывает страницу).

## 5. Проверка в приложении

- [x] 5.1 Проверено на нашей версии до упрощения мейнтейнером. Агент открывает файл с диапазоном и `focus: false`, пока курсор в поле ввода агента (Agents в боковой панели). Проверка: через `.agents/skills/verify` выделение видно, набранный текст попадает в поле ввода, скриншоты приложены к PR. Сделано через настоящий MCP (stdio-мост к собранному приложению) и DOM, без скриншотов: окно приложения оставалось скрытым (`visibilityState: hidden`), скриншоты Tauri MCP возвращали заставку. Поле ввода агента не использовалось, вместо него временный textarea в странице: при `focus: false` фокус остался в нём, выделение строк применилось; без `focus` (вкладка уже открыта) фокус ушёл в редактор.
- [x] 5.2 Два открытия подряд с `preview: true` заменяют одну вкладку-превью; уже открытый в обычной вкладке файл показывается в ней; настройка вкладок-превью выключена → вкладка обычная, в ответе `preview: false`. Проверка: скриншоты полосы вкладок после каждого шага и текст ответа инструмента. Через настоящий MCP, без скриншотов: два превью подряд дали одну вкладку-превью; файл в обычной вкладке вернул `alreadyOpen: true, preview: false`; с выключенной настройкой вкладок-превью ответ `preview: false`.
- [ ] 5.3 Не проверено. Чат агента открыт вкладкой редактора в той же панели: открытие файла с `focus: false` и без `focus`. Войдёт в проверку в приложении change `agent-open-file-followups`. Проверка: записать, что видно (вкладка файла активна, чат скрыт), и `get_current_file` после открытия; результат в design.md, раздел «Риски». Не проверено: агент-провайдер в этом окружении не запускали, чат во вкладке редактора не открывали.
- [x] 5.4 Старый вызов (`filePath`, `line`, `column`) даёт `[success]`, фокус в редакторе, обычная вкладка. Проверка: скриншот и текст ответа. Ответ `[success]` получен, курсор встал в нужную позицию; фокус при первом открытии файла в окне без фокуса не проверить (rAF в скрытом окне не срабатывает), при уже открытой вкладке фокус ушёл в редактор. Скриншота нет.
- [ ] 5.5 Не проверено. Islands Light, Islands Dark и узкое окно. Проверка: скриншоты трёх состояний, выделение и вкладка-превью выглядят как при открытии из Project. Не проверено: окно было скрыто, скриншотов нет; Islands Dark и узкое окно не смотрели.

## 6. Завершение

- [x] 6.1 Сверить `specs/agent-file-opening/spec.md` с кодом main (умолчание `focus`, формат ответа, проверки позиции, Restricted Mode), без истории. Проверка: `openspec validate extend-open-file-in-editor --strict` → valid; `grep -n "раньше\|как прежде\|было" openspec/changes/extend-open-file-in-editor/specs/agent-file-opening/spec.md` → пусто.
- [ ] 6.2 Перед archive нет открытых задач и пометок «не проверено». Проверка: `grep -n "\[ \]\|не проверено" openspec/changes/extend-open-file-in-editor/tasks.md` → пусто.

## 7. Правки после ревью

- [x] 7.1 Убрать допуск `endLine` = число строк + 1; конец последней строки — её номер и большой `endColumn`. Проверка: `cargo nextest run -p ide-host --test integration open_file` → `open_file_in_editor_reports_the_selection_the_editor_keeps` проходит.
- [x] 7.2 Окно отвечает ошибкой, если файл не попал во вкладку (отменённое превью). Проверка: `pnpm vitest run src/features/mcp` → тест «ends without a tab» падал до правки и проходит после.
- [x] 7.3 `selection` в ответе зажимается по тексту файла, для файла без текста его нет; число строк — по более длинному из буфера и диска; `focus: null` — ошибка. Проверка: те же тесты `open_file_*`.
- [x] 7.4 Ограничение окна старой сборки записано в design.md и в docs (en, zh); формулировки про панель и необязательные `alreadyOpen`/`preview` поправлены. Проверка: `cd docs && npx mint broken-links`.
- [x] 7.5 Сверка с main после упрощения мейнтейнером: `focus` по умолчанию не забирается у агента, `side` для вкладки агента, `endColumn` без `endLine` — ошибка, ответ JSON при `endLine`/`focus`/`preview`, `selection` из редактора (`crates/ide-host/src/mcp/edit.rs`, `src/features/mcp/requests.ts`, `crates/ide-core/src/event.rs`).
