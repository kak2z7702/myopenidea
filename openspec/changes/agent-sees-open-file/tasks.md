Задачи заводим, когда change берём в работу. До решения по открытому вопросу 1 из design.md (чип включён по умолчанию) группы 4 и 5 не начинаем. Вопрос задан мейнтейнеру в https://github.com/l0ng-ai/openidea/issues/10493, ответа пока нет.

## 1. Последний текстовый редактор (src/editor)

- [x] 1.1 Добавить `lastText` в `EditorRegistry` и `contextEditor()` в `src/editor/api.ts`. Проверка: `pnpm typecheck` → без ошибок.
- [x] 1.2 Обновлять `lastText` в `setActiveSlot` и переносить его на видимую панель при закрытии вкладки в `src/editor/core/controller.ts`. Проверка: `pnpm vitest run src/editor/core` → новые тесты «вкладка чата не сбрасывает файл», «закрытие вкладки берёт соседнюю панель», «нет текстовых вкладок → null» проходят.

## 2. Снимок и MCP-инструменты (crate ide-host)

- [x] 2.1 В `src/features/mcp/index.ts` брать `contextEditor()` и передавать `visible`. Проверка: `pnpm vitest run src/features/mcp` → тест «активна вкладка чата → снимок с файлом и visible: false» проходит.
- [x] 2.2 Добавить `visible` в `FocusedEditor` и в ответы `get_current_file` и `get_all_open_file_paths`, дополнить описание инструмента. Проверка: `cargo nextest run -p ide-host -E 'test(mcp)'` → тесты инструментов проходят.
- [x] 2.3 Выбирать для инструментов редактора окно проекта, в котором пользователь работал последним (`Registry::window`, crate ide-host). Проверка: `cargo nextest run -p ide-host` → тест `editor_tools_answer_for_the_window_of_the_project_used_last` проходит.
- [x] 2.4 Обновить `docs/en/guide/mcp.mdx` и `docs/zh/guide/mcp.mdx`: поле `visible` и ответ при открытом чате. Проверка: `npx mint broken-links` в `docs/` → без ошибок.

## 3. Поле сообщения и блок для агента (crate ide-agent)

- [x] 3.1 Добавить `EditorContext` и `AgentPrompt.editor`, пересобрать привязки. Проверка: `pnpm gen:bindings` → `git diff --stat src/bindings.ts` показывает только новый тип и поле.
- [x] 3.2 В `blocks()` добавить блок `<ide-context>` с путём относительно `cwd` задачи и пересчётом для worktree. Проверка: `cargo nextest run -p ide-agent -E 'test(editor_context)'` → тесты «путь относительно cwd», «worktree», «файла нет в worktree», «без editor вывод не меняется» проходят.
- [x] 3.3 Проверить, что адаптеры Claude, Codex и Copilot передают блок как текст. Проверка: `cargo nextest run -p ide-agent -E 'test(native)'` → новые тесты по одному на адаптер проходят.
- [x] 3.4 Прогнать crate целиком. Проверка: `cargo nextest run -p ide-agent` и `cargo clippy -p ide-agent -p ide-host --all-targets -- -D warnings` → без ошибок.

## 4. Чип в поле ввода (src/features/agents)

- [ ] 4.1 Показывать чип открытого файла в `Composer.tsx` и не показывать его для виртуальных URI, файлов вне проектов, Restricted Mode и уже упомянутого файла. Проверка: `pnpm vitest run src/features/agents` → тесты на каждое условие проходят.
- [ ] 4.2 Убрать чип кнопкой удаления, вернуть через **Add Context**, сбросить после отправки. Проверка: `pnpm vitest run src/features/agents` → тесты «убран → в сообщении нет editor», «следующее сообщение → чип снова есть» проходят.
- [ ] 4.3 Заполнять `editor` в `toPrompt`/`promptOf`, не заполнять в автоматизациях. Проверка: `pnpm vitest run src/features/agents/agents.test.ts` → тест на поле в отправленном prompt проходит.
- [ ] 4.4 Рисовать чип открытого файла в отправленном сообщении в ленте, нажатие открывает файл. Проверка: `pnpm vitest run src/features/agents` → тест сообщения с `editor` проходит.
- [ ] 4.5 Добавить строки в `en.json` и `zh.json`. Проверка: `pnpm vitest run src/platform/locales/textCatalog.test.ts` → проходит.
- [ ] 4.6 Обновить раздел «Context from the editor» в `docs/en/guide/agents.mdx` и `docs/zh/guide/agents.mdx`. Проверка: `npx mint broken-links` в `docs/` → без ошибок.

## 5. Настройка (src/features/agents)

- [ ] 5.1 Добавить `agents.includeOpenFile` в **Settings › Agents › General**, по умолчанию `true`. Проверка: `pnpm vitest run src/features/agents` → тест «настройка выключена → чипа нет и editor не заполняется» проходит.

## 6. Проверка в приложении

- [ ] 6.1 Открыть файл, открыть чат вкладкой, спросить агента «какой файл у меня открыт?». Проверка: через `.agents/skills/verify` агент называет файл, скриншот приложен к PR.
- [ ] 6.2 Проверить чип в Islands Light и Islands Dark и на узком окне. Проверка: скриншоты трёх состояний, длинное имя файла не ломает строку чипов, фокус с клавиатуры виден, у кнопки удаления есть `aria-label` и подсказка.
- [ ] 6.3 С включённым MCP-сервером вызвать `get_current_file` из задачи при активной вкладке чата. Проверка: ответ содержит файл и `visible: false`.
- [ ] 6.4 Прогнать e2e агентов. Проверка: `pnpm e2e` для фичи агентов → проходит.

## 7. Завершение

- [ ] 7.1 Сверить `specs/agent-editor-context/spec.md` с тем, что получилось после apply: формулировки, имя настройки, поля MCP-ответа. Проверка: `openspec validate agent-sees-open-file` → valid, расхождений со сделанным нет.
- [ ] 7.2 Убрать из deltas историю («было → стало»), имена changes и пути к файлам. Проверка: `grep -n "было\|раньше\|прежн" openspec/changes/agent-sees-open-file/specs -r` → пусто.
- [ ] 7.3 Перед archive убедиться, что в tasks.md нет `[ ]`. Проверка: `grep -n "\[ \]" openspec/changes/agent-sees-open-file/tasks.md` → пусто.
