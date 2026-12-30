Задачи начинаем, когда у issue в `l0ng-ai/openidea` есть метка `planned` (открытый вопрос 1 в proposal.md). Открытый файл задачи (capability `agent-editor-context`) уже в `main`.

## 1. Снимок выделения (фронтенд)

- [ ] 1.1 Добавить `selectionSnapshot(editor)` рядом с `src/features/agents/references.ts`: все диапазоны, основной индекс, текст, `truncated`, `dirty`, лимиты из design.md, подпись для кода библиотеки. Проверка: `pnpm vitest run src/features/agents/references` → тесты на мультикурсор, обрезку, суррогатную пару на границе, выделение до начала строки и виртуальный документ проходят.
- [ ] 1.2 Перевести `report()` в `src/features/mcp/index.ts` на `selectionSnapshot`. Проверка: `pnpm vitest run src/features/mcp/reporters.test.ts` → снимок содержит все диапазоны и при активной вкладке задачи.

## 2. MCP (crate ide-host)

- [ ] 2.1 Расширить `FocusedEditor` в `crates/ide-host/src/mcp/reports.rs` полями `selections`, `primary`, `truncated`, `dirty`. Проверка: `cargo nextest run -p ide-host -E 'test(reports)'` → проходит.
- [ ] 2.2 Добавить в ответ `get_current_file` (`crates/ide-host/src/mcp/editors.rs`) поля `selections`, `truncated`, `isDirty` и обновить описание инструмента. Проверка: `cargo nextest run -p ide-host -E 'test(mcp)'` → интеграционный тест с двумя диапазонами и с обрезкой проходит, `filePath`, `visible`, `selection`, `selectedText` не изменились.
- [ ] 2.3 Обновить `docs/en/guide/mcp.mdx` и `docs/zh/guide/mcp.mdx`. Проверка: `git diff --stat docs/` → изменены только эти два файла.

## 3. Промпт (crate ide-agent)

- [ ] 3.1 Добавить `selections: Vec<PromptSelection>` в `AgentPrompt` (`crates/ide-agent/src/model.rs`). Проверка: `cargo nextest run -p ide-agent` → проходит, старые сохранённые задачи и черновики читаются (тест на десериализацию без поля).
- [ ] 3.2 В `blocks()` (`crates/ide-agent/src/lib.rs`) выдавать текстовый блок `<ide-selection>` с `_meta.openidea.selection` после `<ide-context>`; путь относительно папки задачи и worktree, как в `editor_context_text()`; `prompt_selections()` отбрасывает выделение для слэш-команд. Проверка: `cargo nextest run -p ide-agent -E 'test(blocks) | test(selection)'` → тесты на путь в worktree, экранирование и слэш-команду проходят.
- [ ] 3.3 Убедиться, что блок доходит до Claude, Codex и Copilot без отдельных веток. Проверка: `cargo nextest run -p ide-agent -E 'test(user_message) | test(translate) | test(copilot)'` → в каждом адаптере текст выделения и диапазон есть в том, что уходит агенту.
- [ ] 3.4 Поле `selections` в `AgentEntry::User` и чип в ленте (`crates/ide-agent/src/timeline.rs`). Проверка: `cargo nextest run -p ide-agent -E 'test(timeline)'` → текст выделения не попадает в текст сообщения пользователя, журнал без поля читается.
- [ ] 3.5 Прогнать crate целиком. Проверка: `cargo nextest run -p ide-agent` и `cargo clippy -p ide-agent --all-targets -- -D warnings` → без ошибок.

## 4. Настройка (crate ide-core) и привязки

- [ ] 4.1 Добавить `attach_selection` (`agents.attachSelection`, по умолчанию `true`) в `AgentSettings` (`crates/ide-core/src/settings.rs`) рядом с `attach_open_file`, в `src/platform/agentSettings.ts`, `src/platform/clientSettings.ts`, `src/features/settings/model/schema.ts` и переключатель в `src/features/settings/pages/tools.tsx`. Проверка: `cargo nextest run -p ide-core` и `pnpm vitest run src/features/settings/__tests__/agents.test.ts` → значение по умолчанию и чтение старых настроек без поля проходят.
- [ ] 4.2 Пересобрать привязки. Проверка: `pnpm gen:bindings` → `git diff --stat src/bindings.ts` показывает только `AgentPrompt`, `PromptSelection`, `AgentEntry`, `FocusedEditor` и `AgentSettings`.

## 5. Чип в поле ввода (фронтенд)

- [ ] 5.1 `useComposerSelection()` в `src/features/agents/composerContext.ts` и чип выделения в `Composer.tsx`: следует за выделением, крестик (`removedSelection`), нажатие открывает файл; скрыт при `hasLineReference`, для файла вне проектов окна и там же, где чип открытого файла; пока виден, чип открытого файла того же файла скрыт. Проверка: `pnpm vitest run src/features/agents/composerFolders.test.tsx` → тесты на появление, обновление, крестик, «Send to Agent» на тот же файл и выключенную настройку проходят.
- [ ] 5.2 `toPrompt` кладёт снимок в `AgentPrompt.selections` на момент отправки, очередь не пересъёмывает его. Проверка: `pnpm vitest run src/features/agents/composerSubmission.test.tsx` → проходит.
- [ ] 5.3 Окно задачи получает выделение из окна проекта. Проверка: `pnpm vitest run src/features/agents/taskWindows.test.ts` → проходит.
- [ ] 5.4 Тексты интерфейса во всех файлах `src/platform/locales/text/`. Проверка: `pnpm vitest run src/platform/locales/textCatalog.test.ts` → проходит.
- [ ] 5.5 Раздел «Context from the editor» в `docs/en/guide/agents.mdx` и `docs/zh/guide/agents.mdx`: чип выделения и настройка. Проверка: `git diff --stat docs/` → изменены эти два файла и файлы из 2.3.
- [ ] 5.6 Общие проверки фронтенда. Проверка: `pnpm typecheck`, `pnpm lint` → без ошибок.

## 6. Проверка в приложении

- [ ] 6.1 e2e: выделить код, перейти во вкладку агента, отправить сообщение. Проверка: `pnpm e2e` для фичи агентов → в промпте есть блок выделения с нужным диапазоном и текстом.
- [ ] 6.2 Ручная проверка через `.agents/skills/verify`: мультикурсор, код библиотеки, «Send to Agent» на тот же файл, выключенная настройка. Проверка: агент отвечает про выделенный код; скриншоты приложены к PR.
- [ ] 6.3 Islands Light, Islands Dark, узкое окно. Проверка: скриншоты трёх состояний, чип не ломает раскладку поля ввода, фокус с клавиатуры на крестике виден.

## 7. Завершение

- [ ] 7.1 Сверить `specs/agent-selection/spec.md` с тем, что получилось после apply, и вычистить из него историю до archive. Проверка: `grep -n "сейчас\|раньше\|прежн" openspec/changes/agent-sees-selection/specs/agent-selection/spec.md` → пусто.
- [ ] 7.2 Перед archive в tasks.md нет `[ ]`. Проверка: `grep -n "\[ \]" openspec/changes/agent-sees-selection/tasks.md` → пусто.
- [ ] 7.3 Полный прогон затронутых crate. Проверка: `cargo nextest run -p ide-agent -p ide-host -p ide-core` → без ошибок.
