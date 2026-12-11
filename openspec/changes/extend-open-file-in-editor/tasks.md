Задачи берём в работу после решения по открытым вопросам 1–3 из proposal.md. Если умолчания `focus` и `preview` останутся прежними, правим спеку до кода.

## 1. Решения до кода

- [ ] 1.1 Получить решение мейнтейнера по умолчаниям `focus` и `preview`, формату ответа и `readOnlyHint`. Проверка: ответы записаны в design.md, раздел «Открытые вопросы» без пунктов 1–3.
- [ ] 1.2 Проверить, что делает редактор с колонкой за концом строки и с позицией в файле внутри архива. Проверка: результат записан в design.md, вопрос 4 закрыт.
- [ ] 1.3 Проверить, что `openFile` с `preview: true` для уже открытого файла не создаёт вторую вкладку. Проверка: `pnpm vitest run src/workbench` с новым тестом → проходит, вывод записан в design.md.

## 2. Событие окну (crate ide-core)

- [ ] 2.1 Добавить в `McpUiRequest::OpenFile` поля `end_line`, `end_column`, `focus`, `preview` с `#[serde(default)]`. Проверка: `cargo nextest run -p ide-core` → проходит, включая тест на разбор события без новых полей.
- [ ] 2.2 Пересобрать привязки. Проверка: `pnpm gen:bindings` → `git diff --stat src/bindings.ts` показывает изменения только в `McpUiRequest`.

## 3. Инструмент (crate ide-host)

- [ ] 3.1 Принять `endLine`, `endColumn`, `focus`, `preview` в `open_file_in_editor` и передать в событие. Проверка: `cargo nextest run -p ide-host -E 'test(open_file)'` → новые тесты на передачу параметров проходят.
- [ ] 3.2 Проверять позицию до запроса к окну (`endLine` без `line`, конец раньше начала, строки за концом файла, несохранённый буфер). Проверка: `cargo nextest run -p ide-host -E 'test(open_file)'` → тесты на каждую ошибку проходят, окно не получает запроса.
- [ ] 3.3 Перейти на `ask_value` и собрать JSON-ответ по спеке. Проверка: `cargo nextest run -p ide-host -E 'test(open_file)'` → тест на поля `filePath`, `alreadyOpen`, `preview`, `selection` проходит.
- [ ] 3.4 Вызов только с `filePath`, `line`, `column` работает. Проверка: существующий сценарий в `crates/ide-host/tests/integration/rpc.rs` и тест `tools_that_need_a_window_refuse_in_a_background_project_before_asking` → проходят без правок, кроме ожидаемого ответа.
- [ ] 3.5 Обновить описание инструмента и комментарий про пути вне проекта. Проверка: `cargo nextest run -p ide-host` → тесты на `tools/list` проходят.
- [ ] 3.6 Прогнать crate целиком. Проверка: `cargo nextest run -p ide-host` и `cargo clippy -p ide-host --all-targets -- -D warnings` → без ошибок.

## 4. Окно (src/features/mcp)

- [ ] 4.1 Передавать в `openFile` диапазон, `focus` и `preview` с умолчаниями из решения 1.1 и `scroll: "center"`. Проверка: `pnpm vitest run src/features/mcp/requests.test.tsx` → тесты на перевод в 0-based и на умолчания проходят.
- [ ] 4.2 Отвечать через `mcpRespondWith` значением `alreadyOpen` и `preview`. Проверка: `pnpm vitest run src/features/mcp/requests.test.tsx` → тест на ответ проходит.
- [ ] 4.3 Общие проверки фронтенда. Проверка: `pnpm typecheck`, `pnpm lint`, `pnpm test` → без ошибок.

## 5. Документация

- [ ] 5.1 Описать новые параметры и ответ в разделе про редакторы. Проверка: `git diff --stat docs/` показывает `docs/en/guide/mcp.mdx` и `docs/zh/guide/mcp.mdx`.

## 6. Проверка в приложении

- [ ] 6.1 Агент открывает файл с диапазоном, пока курсор в поле ввода агента. Проверка: через `.agents/skills/verify` выделение видно, набранный текст попадает в поле ввода, скриншоты приложены к PR.
- [ ] 6.2 Два открытия подряд заменяют одну вкладку-превью; уже открытый файл показывается в своей вкладке. Проверка: скриншоты полосы вкладок после каждого шага.
- [ ] 6.3 Islands Light, Islands Dark и узкое окно. Проверка: скриншоты трёх состояний, выделение и вкладка-превью выглядят как при открытии из Project.

## 7. Завершение

- [ ] 7.1 Сверить deltas в `specs/agent-file-opening/spec.md` с тем, что сделано (умолчания, формат ответа, Restricted Mode), и убрать из них историю. Проверка: `openspec validate extend-open-file-in-editor` → valid; в spec.md нет «раньше», «как прежде», «было».
- [ ] 7.2 Перед archive в tasks.md нет открытых задач и пометок «не проверено». Проверка: `grep -n "\[ \]\|не проверено" openspec/changes/extend-open-file-in-editor/tasks.md` → пусто.
