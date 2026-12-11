Задачи начинаем после того, как в работу взят change `agent-sees-open-file` (последний текстовый редактор, снимок для MCP и поле `visible`) и закрыты открытые вопросы 1 и 4 из proposal.md.

## 1. Снимок выделения (фронтенд)

- [ ] 1.1 Добавить `selectionSnapshot(handle)` рядом с `src/features/agents/references.ts`: все диапазоны, основной индекс, текст, `truncated`, `dirty`, лимиты из design.md. Проверка: `pnpm vitest run src/features/agents/references` → тесты на мультикурсор, обрезку, суррогатную пару на границе и выделение до начала строки проходят.
- [ ] 1.2 Перевести `report()` в `src/features/mcp/index.ts` на `selectionSnapshot`. Проверка: `pnpm vitest run src/features/mcp/reporters.test.ts` → снимок содержит все диапазоны и не пустеет при активной вкладке агента.

## 2. MCP (crate ide-host)

- [ ] 2.1 Расширить `FocusedEditor` в `crates/ide-host/src/mcp/reports.rs` полями `selections`, `primary`, `truncated`, `dirty`. Проверка: `cargo nextest run -p ide-host -E 'test(reports)'` → проходит.
- [ ] 2.2 Добавить в ответ `get_current_file` (`crates/ide-host/src/mcp/editors.rs`) поля `selections`, `truncated`, `isDirty` и обновить описание инструмента. Проверка: `cargo nextest run -p ide-host -E 'test(mcp)'` → интеграционный тест с двумя диапазонами и с обрезкой проходит, старые поля не изменились.
- [ ] 2.3 Обновить `docs/en/guide/mcp.mdx` и `docs/zh/guide/mcp.mdx`. Проверка: `git diff --stat docs/` → изменены только эти два файла.

## 3. Промпт (crate ide-agent)

- [ ] 3.1 Добавить `selections: Vec<PromptSelection>` в `AgentPrompt` (`crates/ide-agent/src/model.rs`). Проверка: `cargo nextest run -p ide-agent` → проходит, старые сохранённые задачи читаются (тест на десериализацию без поля).
- [ ] 3.2 В `blocks()` (`crates/ide-agent/src/lib.rs`) выдавать блок выделения: `resource` с `_meta.openidea.selection` при `embeddedContext` и текстовый блок без него. Проверка: `cargo nextest run -p ide-agent -E 'test(blocks)'` → оба варианта проходят.
- [ ] 3.3 Ветки для выделения в адаптерах Claude (`native/claude/mod.rs`), Codex (`native/codex/translate.rs`) и Copilot (`native/copilot/mod.rs`, по итогам открытого вопроса 3). Проверка: `cargo nextest run -p ide-agent -E 'test(user_message) | test(translate)'` → текст выделения и диапазон доходят до каждого агента.
- [ ] 3.4 Показ выделения чипом в истории (`crates/ide-agent/src/timeline.rs`). Проверка: `cargo nextest run -p ide-agent -E 'test(timeline)'` → текст выделения не попадает в текст сообщения пользователя.
- [ ] 3.5 Прогнать crate целиком. Проверка: `cargo nextest run -p ide-agent` и `cargo clippy -p ide-agent --all-targets -- -D warnings` → без ошибок.

## 4. Настройка (crate ide-core) и привязки

- [ ] 4.1 Добавить `attach_selection` (`agents.attachSelection`, по умолчанию `true`) в `AgentSettings` (`crates/ide-core/src/settings.rs`) и переключатель в Settings › Agents. Проверка: `cargo nextest run -p ide-core` → тест на значение по умолчанию и на чтение старого файла настроек без поля проходит.
- [ ] 4.2 Пересобрать привязки. Проверка: `pnpm gen:bindings` → `git diff --stat src/bindings.ts` показывает только `AgentPrompt`, `PromptSelection`, `FocusedEditor` и `AgentSettings`.

## 5. Чип в поле ввода (фронтенд)

- [ ] 5.1 Добавить `selection` в `ComposerDraft` и чип выделения в поле ввода: следует за выделением, крестик, нажатие открывает файл. Проверка: `pnpm vitest run src/features/agents` → тесты на появление, обновление, крестик и выключенную настройку проходят.
- [ ] 5.2 `toPrompt` кладёт снимок в `AgentPrompt.selections` на момент отправки, очередь не пересъёмывает его. Проверка: `pnpm vitest run src/features/agents/composerSubmission.test.tsx` → проходит.
- [ ] 5.3 «Send to Agent» закрепляет чип со снимком, упоминание `@файл:строки` остаётся. Проверка: `pnpm vitest run src/features/agents/sendToAgent.test.ts` → проходит.
- [ ] 5.4 Окно задачи получает выделение из окна проекта. Проверка: `pnpm vitest run src/features/agents/taskWindows.test.ts` → проходит.
- [ ] 5.5 Тексты интерфейса во всех файлах `src/platform/locales` (en, zh, zh-TW, ru, es, fr, ko, pl, pt, tr). Проверка: `pnpm vitest run src/platform/locales/textCatalog.test.ts` → проходит.
- [ ] 5.6 Общие проверки фронтенда. Проверка: `pnpm typecheck`, `pnpm lint` → без ошибок.

## 6. Проверка в приложении

- [ ] 6.1 e2e: выделить код, перейти во вкладку агента, отправить сообщение. Проверка: `pnpm e2e` для фичи агентов → в промпте есть блок выделения с нужным диапазоном и текстом.
- [ ] 6.2 Ручная проверка через `.agents/skills/verify`: мультикурсор, несохранённый файл, выключенная настройка. Проверка: агент отвечает про выделенный код; скриншоты приложены к PR.
- [ ] 6.3 Islands Light, Islands Dark, узкое окно. Проверка: скриншоты трёх состояний, чип не ломает раскладку поля ввода, фокус с клавиатуры на крестике виден.

## 7. Завершение

- [ ] 7.1 Сверить `specs/agent-selection/spec.md` с тем, что получилось после apply, и вычистить из него историю до archive. Проверка: `grep -n "сейчас\|раньше\|прежн" openspec/changes/agent-sees-selection/specs/agent-selection/spec.md` → пусто.
- [ ] 7.2 Перед archive в tasks.md нет `[ ]`. Проверка: `grep -n "\[ \]" openspec/changes/agent-sees-selection/tasks.md` → пусто.
- [ ] 7.3 Полный прогон затронутых crate. Проверка: `cargo nextest run -p ide-agent -p ide-host -p ide-core` → без ошибок.
