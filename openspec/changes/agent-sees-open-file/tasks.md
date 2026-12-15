Состояние сверено с `upstream/main` (690566ede) после слияния PR #10490, #10491 и #10492. Чип включён по умолчанию (#10493). Незакрытые пункты: нет в `main`, решение о них за мейнтейнером и пользователем.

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

- [ ] 4.1 Чип в `Composer.tsx` (`FileChip`) показывается, кроме виртуальных URI (`composerContext.ts`, `isVirtualUri`), файлов вне проектов (`referenceOf` без пути), задач-автоматизаций и редакторов сообщений (`edit:`), сообщений с `!` и слэш-команд. Нет в `main`: скрытие в Restricted Mode (`grep -n -i "trusted\|restricted" Composer.tsx composerContext.ts` по `upstream/main` — пусто) и скрытие, когда файл уже упомянут через `@` (не нашёл в `Composer.tsx`).
- [ ] 4.2 Убрать чип можно кнопкой удаления и Backspace в пустом поле (`Composer.tsx`, `removeEditor`); тесты в `composerFolders.test.tsx`. Нет в `main`: пункта **Add Context**, возвращающего чип (`grep -n "removedEditor" src` по `upstream/main` — только кнопка и сброс при смене файла). Сделано иначе: после отправки чип остаётся убранным, пока не сменится файл (`store.ts`, `clearSubmittedComposer`), а не возвращается в следующем сообщении.
- [x] 4.3 `editor` заполняет `outgoingPrompt` через `editorContext(key)` (`src/features/agents/store.ts`, `composerContext.ts`); автоматизации: `editor: None` (`crates/ide-host/src/mcp/automations.rs`), отложенные ходы отбрасывает `Task::editor_note` (`crates/ide-agent/src/lib.rs`, тест `scheduled_turns_omit_editor_context`). Тест на поле в prompt — `composerFolders.test.tsx`, не `agents.test.ts`.
- [ ] 4.4 Чип открытого файла в отправленном сообщении в ленте. Нет в `main`: `grep -n "editor" src/features/agents/session/messages.tsx` по `upstream/main` — пусто, `AgentEntry::User` поля `editor` не хранит.
- [x] 4.5 Строка «Remove Open File» есть в `src/platform/locales/text/en.json` и `zh.json`. Других строк нет, потому что нет остального UI (4.2, 4.4, 5.1).
- [ ] 4.6 Раздел «Context from the editor» в `docs/en/guide/agents.mdx` (строка 119) и `docs/zh/guide/agents.mdx` (строка 119) про открытый файл не говорит (последний коммит #10228, до #10491). Нет в `main`.

## 5. Настройка (src/features/agents)

- [ ] 5.1 Настройка `agents.includeOpenFile`. Нет в `main`: `git grep -i includeOpenFile upstream/main` — пусто. Мейнтейнер включил чип по умолчанию без выключателя; решение — оставить так или просить настройку.

## 6. Проверка в приложении

- [ ] 6.1 Спросить агента «какой файл у меня открыт?». Не выполнялось, доказательств в `main` нет.
- [ ] 6.2 Чип в Islands Light и Islands Dark и на узком окне. Не выполнялось, скриншотов в репо нет.
- [ ] 6.3 `get_current_file` при активной вкладке чата с включённым MCP: ответ `visible: false`. Не выполнялось; на уровне кода покрыто тестами `crates/ide-host/tests/integration/mcp.rs` и `reporters.test.ts`.
- [ ] 6.4 e2e агентов. В `main` добавлен `e2e/agentComposerSendAfterSendToAgent.spec.ts` (+22 строки); прогон `pnpm e2e` не выполнялся.

## 7. Завершение

- [x] 7.1 `specs/agent-editor-context/spec.md` сверена с кодом `main`: убраны чип в ленте, настройка, **Add Context**, Restricted Mode, «уже упомянут», `activeFileVisible`; добавлены `visible` для агента, Backspace, слэш-команды, `activeFilePath`. `openspec validate agent-sees-open-file --strict` проходит.
- [x] 7.2 В deltas нет истории, имён changes и путей к файлам. Проверка: `grep -n "было\|раньше\|прежн" openspec/changes/agent-sees-open-file/specs -r` — пусто.
- [ ] 7.3 Перед archive в tasks.md не должно остаться `[ ]`. Остались 4.1, 4.2, 4.4, 4.6, 5.1, 6.1-6.4: решение пользователя, архивировать с остатком или оставить открытым.
