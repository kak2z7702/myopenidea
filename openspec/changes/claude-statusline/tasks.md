Код пишем в worktree от `upstream/main`, ветка `feat/claude-statusline`. Два PR: группы 1–3 (бэкенд), группы 4–6 (интерфейс).

## 1. Бэкенд: настройки и запуск (crate `ide-agent`)

- [ ] 1.1 Тесты разбора слоёв в `crates/ide-agent/src/statusline.rs`: приоритет local > project > user; нет файла; битый JSON; `type` не `command`; пустая `command`; `refreshInterval` и `padding`. Проверка: `cargo nextest run -p ide-agent -E 'test(statusline::settings)'` → новые тесты падают до реализации.
- [ ] 1.2 Реализовать поиск слоёв (каталог Claude по `config_dir` и `CLAUDE_CONFIG_DIR`, проектные слои только при флаге доверия). Проверка: `cargo nextest run -p ide-agent -E 'test(statusline::settings)'` → зелёные.
- [ ] 1.3 Тесты сборки JSON: поля из задачи, `used_percentage` при `size == 0` равен `null`, нет секретов, `effort` отсутствует без поддержки. Проверка: `cargo nextest run -p ide-agent -E 'test(statusline::input)'` → зелёные.
- [ ] 1.4 Тесты запуска (команда `printf`/`cat` на Unix, пропуск на Windows): код 0 и первая строка, ненулевой код, таймаут 5 с (в тесте короче), лимит 4 КБ, отмена, `COLUMNS`/`LINES` в окружении, stdin получен. Проверка: `cargo nextest run -p ide-agent -E 'test(statusline::run)'` → зелёные.
- [ ] 1.5 Реализовать запуск (`spawn_blocking`, убийство группы процессов, `CancellationToken`). Проверка: `cargo nextest run -p ide-agent` → без падений целиком (меняли `pub fn`).

## 2. IPC и привязки (crate `ide-host`)

- [ ] 2.1 Команда `agent_statusline` в `crates/ide-host/src/ops/agent.rs` с `#[command(trust = trusted)]`, в `domain!`; читает `agents.showClaudeStatusLine` и доверие. Проверка: `cargo nextest run -p ide-host -E 'test(statusline)'` → тесты: выключено, недоверенный, чужая задача, успех.
- [ ] 2.2 `pnpm gen:bindings`, закоммитить `src/bindings.ts`. Проверка: `pnpm gen:bindings && git diff --stat src/bindings.ts` → только новые типы и команда.
- [ ] 2.3 Проверка на удалённом `openidea-server`: собрать `cargo build -p ide-host --bin openidea-server`, вызвать команду через Tauri MCP `ipc_execute_command` для удалённого проекта. Проверка: вывод команды `hostname` показывает хост сервера.

## 3. Настройка-галочка: бэкенд-часть (crate `ide-core`)

- [ ] 3.1 Поле `show_claude_status_line` (`true` по умолчанию) в `AgentSettings`, `crates/ide-core/src/settings.rs`; тест по образцу теста `showCost`: старый JSON без ключа даёт `true`. Проверка: `cargo nextest run -p ide-core -E 'test(status_line)'` → зелёные.
- [ ] 3.2 Прогнать крейты, где менялись типы. Проверка: `cargo nextest run -p ide-core -p ide-workspace` → без падений.
- [ ] 3.3 Перед PR. Проверка: `cargo fmt --all --check` и `cargo clippy -p ide-agent -p ide-host -p ide-core --all-targets -- -D warnings` → без замечаний.

## 4. Интерфейс: парсер, хук, компонент

- [ ] 4.1 Тесты `src/features/agents/statusline/ansi.test.ts`: SGR 30–37 и 90–97, сброс, жирный, OSC 8 вырезан, `<b>` остаётся текстом, управляющие символы, обрезка до 200 символов, 256-цвета отброшены. Проверка: `pnpm vitest run src/features/agents/statusline/ansi.test.ts` → падают до реализации.
- [ ] 4.2 Реализовать `ansi.ts` без lookbehind (WebKit). Проверка: `pnpm vitest run src/features/agents/statusline/ansi.test.ts src/platform/webkitCompatibility.test.ts` → зелёные.
- [ ] 4.3 Хук `useClaudeStatusline(task)`: запрос при показе, после хода, при смене модели и effort, по `refreshInterval`, троттлинг 5 с, отмена по `RequestId`, без запроса для не-Claude, недоверенного проекта и выключенной галочки. Тесты с фейковыми таймерами. Проверка: `pnpm vitest run src/features/agents/statusline` → зелёные, перерисовка без смены зависимостей запроса не создаёт.
- [ ] 4.4 Компонент строки и слот `footer` в `Composer.tsx`; подключение в `session/SessionComposer.tsx`; стили в CSS Modules только токенами. Проверка: `pnpm vitest run src/features/agents/session src/features/agents/composerOptimizePrompt.test.tsx` → без падений; тест: нет строки у `codex`.
- [ ] 4.5 Доступность: `role="group"`, `aria-label`, тултип, нет в Tab-порядке. Проверка: тест компонента по роли и имени в `pnpm vitest run src/features/agents/statusline`.

## 5. Настройка-галочка: интерфейс и тексты

- [ ] 5.1 Ключ в `src/platform/agentSettings.ts`, разбор в `src/features/settings/model/schema.ts`, группа «Claude Code» на странице Agents › Chat (`src/features/settings/pages/tools.tsx`), проверить, нужен ли ключ в `src/platform/clientSettings.ts`. Проверка: `pnpm vitest run src/features/settings/__tests__/agents.test.ts` → тест на значение по умолчанию и разбор.
- [ ] 5.2 Тексты в `src/platform/locales/text/en.json` и `zh.json`. Проверка: `pnpm vitest run src/platform/locales/textCatalog.test.ts src/platform/i18n.test.ts` → зелёные.
- [ ] 5.3 Общие проверки. Проверка: `pnpm typecheck`, `pnpm lint`, `pnpm format:check`, `pnpm knip` → без новых замечаний; `pnpm build` → собирается.
- [ ] 5.4 Документация: страница про окно агентов в `docs/en/` и `docs/zh/` получает абзац об условиях показа. Проверка: `grep -rn "status line" docs/en docs/zh` → абзац в обоих языках.

## 6. Проверка в приложении

- [ ] 6.1 `pnpm dev:app`, по `pnpm dev:status` убедиться, что порт MCP наш. Проверка: порт и каталог worktree в отчёте.
- [ ] 6.2 В доверенном проекте с `statusLine` из критерия проверки: строка появляется, меняется после хода и смены модели. Проверка: скриншоты до и после в `target/verify-statusline/`.
- [ ] 6.3 Цветной вывод, длинная строка, вывод с `<b>` и OSC 8. Проверка: скриншоты в Islands Light и Islands Dark и в узком окне.
- [ ] 6.4 Недоверенный проект, выключенная галочка, падающая команда, зависшая команда, агент Codex. Проверка: строки нет, в журнале IDE причина без вывода команды.
- [ ] 6.5 Клавиатура: Tab не останавливается на строке; фокус композера не сбит после обновления. Проверка: нумерованные скриншоты или запись.
- [ ] 6.6 Удалённый проект на `openidea-server`. Проверка: строка с хостом сервера.

## 7. Сверка deltas

- [ ] 7.1 Сверить `specs/agent-statusline/spec.md` с итогами apply (таймаут, лимиты, перечень полей stdin, ключ настройки) и убрать из текста историю. Проверка: `openspec validate claude-statusline --strict` → valid.
- [ ] 7.2 Перед archive. Проверка: `cargo nextest run -p ide-agent -p ide-host -p ide-core` → без падений; в `tasks.md` нет `[ ]`.
