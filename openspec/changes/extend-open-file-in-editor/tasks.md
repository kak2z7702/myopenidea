Задачи берём в работу после вашего «ок» на открытые вопросы 1–3 из proposal.md (рекомендации уже учтены в design.md и spec.md). Если ответ другой, сначала правим artifacts.

Имена тестов ниже — предлагаемые. Тесты Rust живут в `crates/ide-host/tests/integration/mcp.rs`; окно в них изображают, читая `h.request_in("main")` и отвечая `h.host.mcp_requests.answer_with(...)` (образец — `config_run_window`).

## 1. Событие окну (crate ide-core)

- [ ] 1.1 Добавить в `McpUiRequest::OpenFile` (`crates/ide-core/src/event.rs`) поля `end_line`, `end_column`, `focus`, `preview` с `#[serde(default)]`. Проверка: `cargo nextest run -p ide-core` → проходит, включая новый тест в `mod tests` файла `event.rs` на разбор `{"type":"openFile","path":…,"line":1,"column":1}` без новых полей.
- [ ] 1.2 Пересобрать привязки. Проверка: `pnpm gen:bindings`, затем `git diff --stat src/bindings.ts` → изменения только в `McpUiRequest`.

## 2. Инструмент (crate ide-host)

- [ ] 2.1 Добавить `opt_bool` рядом с `opt_i64` в `crates/ide-host/src/mcp/tool.rs`. Проверка: `cargo check -p ide-host` → без ошибок.
- [ ] 2.2 Принять `endLine`, `endColumn`, `focus`, `preview` в `open_file_in_editor` (`crates/ide-host/src/mcp/edit.rs`), добавить их в `.param(...)` и передать в событие. Проверка: `cargo nextest run -p ide-host -E 'test(open_file_in_editor)'` → тест `open_file_in_editor_passes_range_focus_and_preview` проходит.
- [ ] 2.3 Проверять позицию до запроса к окну, только если передан `line` (`endLine` без `line`, конец раньше начала, строки за концом файла, несохранённый буфер, файл без текста — проверку пропускаем). Проверка: `cargo nextest run -p ide-host -E 'test(open_file_in_editor)'` → тест `open_file_in_editor_rejects_bad_positions_without_asking` проходит, в `h.events` нет `McpRequest`.
- [ ] 2.4 Перейти на `ask_value`: ответ `[success]` без новых параметров, иначе JSON с `filePath`, `alreadyOpen`, `preview`, `selection`; без значения от окна `alreadyOpen` и `preview` опустить. Проверка: `cargo nextest run -p ide-host -E 'test(open_file_in_editor)'` → тесты `open_file_in_editor_answers_json_with_new_parameters` и `open_file_in_editor_keeps_success_for_old_calls` проходят.
- [ ] 2.5 Старые вызовы не сломаны. Проверка: `cargo nextest run -p ide-host -E 'test(tools_that_need_a_window_refuse_in_a_background_project_before_asking) | test(restricted_projects_have_only_read_tools_and_remote_projects_explain_the_limitation)'` и тест `rpc.rs` с вызовом `open_file_in_editor` (`line` 674, ищите по имени инструмента) → проходят без правок.
- [ ] 2.6 Обновить описание инструмента (`edit.rs`): диапазон, единицы колонок, `focus`, `preview` и подсказка агенту (несколько мест — ссылки в тексте, одно место сразу — инструмент, после открытия сказать пользователю, что открыто). Проверка: `cargo nextest run -p ide-host -E 'test(open_file_in_editor_description)'` → тест `open_file_in_editor_description_guides_the_agent` читает `tools/list` через `Registry::tools` и находит в описании подсказку и в схеме четыре новых параметра.
- [ ] 2.7 Поправить комментарий про пути вне проекта (`edit.rs:434`) и прогнать crate целиком. Проверка: `cargo nextest run -p ide-host` → проходит; `cargo fmt --all --check` и `cargo clippy -p ide-host --all-targets -- -D warnings` → без замечаний.

## 3. Окно (src/features/mcp)

- [ ] 3.1 В ветке открытия файла `handleMcpRequest` (`src/features/mcp/requests.ts`) передавать в `openFile` диапазон, `scroll: "center"`, `focus: focus ?? true`, `preview: preview ?? false`. Проверка: `pnpm vitest run src/features/mcp/requests.test.tsx` → тест «opens a file with zero-based UTF-16 coordinates and reports errors» обновлён под новый набор опций, новые тесты на диапазон (`endLine`/`endColumn` в 0-based) и на `focus: false`, `preview: true` проходят.
- [ ] 3.2 Отвечать через `respondValue` JSON `{ alreadyOpen, preview }`, где `alreadyOpen` берётся из `openPaths()` до открытия, а `preview` — из `activeInput({ previewOnly: true })` после. Расширить мок `editorService()` в тесте полями `openPaths` и `activeInput`. Проверка: `pnpm vitest run src/features/mcp/requests.test.tsx` → тесты на ответ (файл уже открыт, превью выключено в настройках) и на ошибку `openFile` проходят.
- [ ] 3.3 Общие проверки фронтенда. Проверка: `pnpm typecheck`, `pnpm lint`, `pnpm format:check`, `pnpm knip` → без ошибок; `pnpm test` проходит (долго, несколько минут).

## 4. Документация

- [ ] 4.1 Описать новые параметры, ответ и то, что `focus` управляет только фокусом клавиатуры, в `docs/en/guide/mcp.mdx` (раздел `## Tools`, строка таблицы «Editors», и список заметок после неё рядом с абзацем про `visible`, строка 111). Проверка: `git diff --stat docs/en` показывает только `mcp.mdx`.
- [ ] 4.2 То же в `docs/zh/guide/mcp.mdx` (строки 91 и 114). Проверка: `git diff --stat docs/zh` показывает только `mcp.mdx`; `cd docs && npx mint broken-links` → без новых ошибок (если команда доступна, иначе `npx mint dev` открывает страницу).

## 5. Проверка в приложении

- [ ] 5.1 Агент открывает файл с диапазоном и `focus: false`, пока курсор в поле ввода агента (Agents в боковой панели). Проверка: через `.agents/skills/verify` выделение видно, набранный текст попадает в поле ввода, скриншоты приложены к PR.
- [ ] 5.2 Два открытия подряд с `preview: true` заменяют одну вкладку-превью; уже открытый в обычной вкладке файл показывается в ней; настройка вкладок-превью выключена → вкладка обычная, в ответе `preview: false`. Проверка: скриншоты полосы вкладок после каждого шага и текст ответа инструмента.
- [ ] 5.3 Чат агента открыт вкладкой редактора в той же панели: открытие файла с `focus: false`. Проверка: записать, что видно (вкладка файла активна, чат скрыт), и `get_current_file` после открытия; результат в design.md, раздел «Риски».
- [ ] 5.4 Старый вызов (`filePath`, `line`, `column`) даёт `[success]`, фокус в редакторе, обычная вкладка. Проверка: скриншот и текст ответа.
- [ ] 5.5 Islands Light, Islands Dark и узкое окно. Проверка: скриншоты трёх состояний, выделение и вкладка-превью выглядят как при открытии из Project.

## 6. Завершение

- [ ] 6.1 Сверить `specs/agent-file-opening/spec.md` с тем, что сделано (умолчания, формат ответа, Restricted Mode), и убрать историю. Проверка: `openspec validate extend-open-file-in-editor --strict` → valid; `grep -n "раньше\|как прежде\|было" openspec/changes/extend-open-file-in-editor/specs/agent-file-opening/spec.md` → пусто.
- [ ] 6.2 Перед archive нет открытых задач и пометок «не проверено». Проверка: `grep -n "\[ \]\|не проверено" openspec/changes/extend-open-file-in-editor/tasks.md` → пусто.
