Состояние сверено с `upstream/main` (690566ede) после слияния PR #10490, #10491 и #10492. Чип включён по умолчанию (#10493). Пункты, которых нет в `main`, перенесены в `agent-open-file-followups` или отклонены решением мейнтейнера.

## 1. Последний текстовый редактор (src/editor)

- [x] 1.1 Последний текстовый редактор: в `main` это `lastTextEditor()` (PR #10492, `src/editor/core/controller.ts`), наши `lastText` и `contextEditor()` не вошли. Проверка: `pnpm typecheck` → без ошибок.
- [x] 1.2 `lastTextTabId` обновляется при активации текстовой вкладки и сбрасывается при закрытии (`controller.ts`, тесты в `controller.test.ts`); перенос на соседнюю панель в `main` не искал. Проверка: `pnpm vitest run src/editor/core` → новые тесты «вкладка чата не сбрасывает файл», «закрытие вкладки берёт соседнюю панель», «нет текстовых вкладок → null» проходят.

## 2. Снимок и MCP-инструменты (crate ide-host)

- [x] 2.1 Снимок берёт последний текстовый редактор при активной вкладке чата. Сделано иначе: вместо `visible` фронтенд шлёт `agentFallback: true` (`src/features/mcp/index.ts`, тест `src/features/mcp/reporters.test.ts`).
- [x] 2.2 `get_current_file` отдаёт `visible: !agent_fallback` (`crates/ide-host/src/mcp/editors.rs`), описание инструмента дополнено. Сделано иначе: отдельного поля `FocusedEditor.visible` и `activeFileVisible` в `get_all_open_file_paths` нет, `activeFilePath` пуст, пока файл за вкладкой чата (`Reports::focused`, `reports.rs`).
- [x] 2.3 `Registry::window` выбирает окно по последнему фокусу (`crates/ide-host/src/mcp/mod.rs`, `Reports::most_recently_focused_first`); тест `editor_tools_answer_for_the_window_of_the_project_used_last` в `crates/ide-host/tests/integration/mcp.rs`.
- [x] 2.4 Поле `visible` и ответ при открытом чате описаны в `docs/en/guide/mcp.mdx` (строка 111) и `docs/zh/guide/mcp.mdx` (строка 114).

## 3. Поле сообщения и блок для агента (crate ide-agent)

- [x] 3.1 Добавить `EditorContext` и `AgentPrompt.editor`, пересобрать привязки. Проверка: `pnpm gen:bindings` → `git diff --stat src/bindings.ts` показывает только новый тип и поле.
- [x] 3.2 В `blocks()` добавить блок `<ide-context>` с путём относительно `cwd` задачи и пересчётом для worktree. Проверка: `cargo nextest run -p ide-agent -E 'test(editor_context)'` → тесты «путь относительно cwd», «worktree», «файла нет в worktree», «без editor вывод не меняется» проходят.
- [x] 3.3 Проверить, что адаптеры Claude, Codex и Copilot передают блок как текст. Проверка: `cargo nextest run -p ide-agent -E 'test(native)'` → новые тесты по одному на адаптер проходят.
- [x] 3.4 Прогнать crate целиком. Проверка: `cargo nextest run -p ide-agent` и `cargo clippy -p ide-agent -p ide-host --all-targets -- -D warnings` → без ошибок.

## 4. Чип в поле ввода (src/features/agents)

- [x] 4.1 Чип в `Composer.tsx` (`FileChip`) показывается, кроме виртуальных URI (`composerContext.ts`, `isVirtualUri`), файлов вне проектов (`referenceOf` без пути), задач-автоматизаций и редакторов сообщений (`edit:`), сообщений с `!` и слэш-команд. Скрытие в Restricted Mode: перенесено в `agent-open-file-followups` (вопрос; `agent_prompt` требует доверия, путь наружу не уходит). Скрытие, когда файл уже упомянут через `@`: не берём — решение мейнтейнера, #10493.
- [x] 4.2 Убрать чип можно кнопкой удаления и Backspace в пустом поле (`Composer.tsx`, `removeEditor`); тесты в `composerFolders.test.tsx`. Пункт **Add Context**: не берём — решение мейнтейнера, #10493. Сделано иначе: после отправки чип остаётся убранным, пока не сменится файл (`store.ts`, `clearSubmittedComposer`), а не возвращается в следующем сообщении.
- [x] 4.3 `editor` заполняет `outgoingPrompt` через `editorContext(key)` (`src/features/agents/store.ts`, `composerContext.ts`); автоматизации: `editor: None` (`crates/ide-host/src/mcp/automations.rs`), отложенные ходы отбрасывает `Task::editor_note` (`crates/ide-agent/src/lib.rs`, тест `scheduled_turns_omit_editor_context`). Тест на поле в prompt — `composerFolders.test.tsx`, не `agents.test.ts`.
- [x] 4.4 Чип открытого файла в отправленном сообщении в ленте: не берём — решение мейнтейнера, #10493. Поле `editor` в `AgentEntry::User` ради Resume: перенесено в `agent-open-file-followups`.
- [x] 4.5 Строка «Remove Open File» есть в `src/platform/locales/text/en.json` и `zh.json`. Других строк нет, потому что нет остального UI (4.2, 4.4, 5.1).
- [x] 4.6 Раздел «Context from the editor» в `docs/{en,zh}/guide/agents.mdx` про открытый файл: перенесено в `agent-open-file-followups`.

## 5. Настройка (src/features/agents)

- [x] 5.1 Настройка `agents.includeOpenFile`: не берём — решение мейнтейнера, #10493 (чип включён по умолчанию без выключателя).

## 6. Проверка в приложении

- [x] 6.1 Спросить агента «какой файл у меня открыт?». Перенесено в `agent-open-file-followups`.
- [x] 6.2 Чип в Islands Light и Islands Dark и на узком окне. Перенесено в `agent-open-file-followups`.
- [x] 6.3 `get_current_file` при активной вкладке чата с включённым MCP: ответ `visible: false`. Перенесено в `agent-open-file-followups`; на уровне кода покрыто тестами `crates/ide-host/tests/integration/mcp.rs` и `reporters.test.ts`.
- [x] 6.4 e2e агентов. В `main` добавлен `e2e/agentComposerSendAfterSendToAgent.spec.ts` (+22 строки); прогон перенесён в `agent-open-file-followups`.

## 7. Завершение

- [x] 7.1 `specs/agent-editor-context/spec.md` сверена с кодом `main`: убраны чип в ленте, настройка, **Add Context**, Restricted Mode, «уже упомянут», `activeFileVisible`; добавлены `visible` для агента, Backspace, слэш-команды, `activeFilePath`. `openspec validate agent-sees-open-file --strict` проходит.
- [x] 7.2 В deltas нет истории, имён changes и путей к файлам. Проверка: `grep -n "было\|раньше\|прежн" openspec/changes/agent-sees-open-file/specs -r` — пусто.
- [x] 7.3 Незакрытых пунктов нет: остаток перенесён в `agent-open-file-followups` (Resume, Restricted Mode, документация, проверка в приложении) или отклонён решением мейнтейнера (#10493).
