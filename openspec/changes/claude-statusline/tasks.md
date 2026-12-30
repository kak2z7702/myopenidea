Значение по умолчанию: выключено (opt-in), решение принято мейнтейнером в #11767. Код пишем в worktree от `upstream/main`. Два PR, второй поверх первого: группы 0–3 в ветке `feat/claude-statusline-backend` (бэкенд и совместимость типов), группы 4–6 в `feat/claude-statusline-ui` (интерфейс).

## 0. Настройка хоста (первый PR)

- [x] 0.1 Добавить `AgentSettings.show_claude_status_line` в `ide-core` и путь в `USER_ONLY` в `ide-workspace`. Проверка: `cargo nextest run -p ide-core -p ide-workspace -E 'test(status_line)'` → старые настройки без ключа дают согласованный default, явное false сохраняется после загрузки, проектный файл и запись через API не могут его переопределить.

## 1. Бэкенд: настройки и запуск (crate `ide-agent`)

- [x] 1.1 Тесты разбора слоёв в `crates/ide-agent/src/statusline/settings.rs`: приоритет local > project > user; нет файла; битый JSON пропускается, неверный объект в старшем слое блокирует нижние; worktree с каталогом и без него; `refreshInterval` отсутствует, неверен, ниже минимума или больше него. Проверка: `cargo nextest run -p ide-agent -E 'test(statusline::settings)'` → новые тесты падают до реализации.
- [x] 1.2 Реализовать поиск слоёв (каталог Claude по `config_dir` и `CLAUDE_CONFIG_DIR`, проектные слои только при флаге доверия). Проверка: `cargo nextest run -p ide-agent -E 'test(statusline::settings)'` → зелёные.
- [x] 1.3 Реализовать и проверить сборку JSON для native и ACP: `session_id` не передаётся ни для одного провайдера, неизвестная модель пропущена, USD и credits различаются, used не подставляется в total_input_tokens, `used_percentage` при `size == 0` равен `null`, нет секретов, `effort` отсутствует без поддержки. Проверка: `cargo nextest run -p ide-agent -E 'test(statusline::input)'` → зелёные.
- [x] 1.4 Тесты запуска (тестовый процесс на Unix и Windows): код 0 и первая строка, ненулевой код, таймаут 5 с (в тесте короче), лимит 4096 байт с UTF-8 на границе, большой stdout и stderr, потомок с открытым pipe, отмена, `COLUMNS`/`LINES` в окружении, stdin получен, `ESC[2K`, `ESC[G` и одиночный `\r` внутри строки вычищены, SGR сохранены. Проверка: `cargo nextest run -p ide-agent -E 'test(statusline::run)'` → зелёные.
- [x] 1.5 Реализовать запуск, очистку OSC, erase-line, перевода курсора, одиночного `\r` и прочих управляющих кодов с сохранением SGR, остановку дерева процессов по таймауту и отмене. До реализации тесты 1.4 должны падать. Проверка: `cargo nextest run -p ide-agent` → без падений целиком (меняли `pub fn`).

## 2. IPC и привязки (crate `ide-host`)

- [x] 2.1 Команда `agent_statusline` в `crates/ide-host/src/ops/agent.rs` с `#[command(trust = trusted)]`, в `domain!`; читает `agents.showClaudeStatusLine` и доверие. Проверка: `cargo nextest run -p ide-host -E 'test(statusline)'` → тесты: выключено, недоверенный, чужая задача, архив, другой агент, одновременные запросы, отмена, текст с интервалом при успехе и интервал без текста при ошибке.
- [x] 2.2 `pnpm gen:bindings`, закоммитить `src/bindings.ts`. Проверка: `pnpm gen:bindings && git diff --stat src/bindings.ts` → только новые типы, поле настройки и команда.
- [x] 2.3 Проверка на удалённом `openidea-server`: собрать `cargo build -p ide-host --bin openidea-server`, вызвать команду через Tauri MCP `ipc_execute_command` для удалённого проекта. Проверка: вывод команды `hostname` показывает хост сервера. Проверено 2026-12-30: upstream/main 76e24631d, `openidea-server` linux-arm64 в локальном docker-контейнере по SSH, сервер поставило само приложение. Команду `agent_statusline` вызвали из окна удалённого проекта через `remote_invoke` (прямой `ipc_execute_command` пошёл бы в настольное приложение): при выключенной настройке `text: null` и запусков нет, при включённой на сервере строка начинается с `oi-remote-verify` (имя контейнера, наша машина называется иначе). `claude` на сервере не установлен, поэтому модели и контекста в строке нет.

## 3. Совместимость настроек и проверки первого PR

- [x] 3.1 Согласовать default и разбор в `src/platform/agentSettings.ts` и `src/features/settings/model/schema.ts`. Оставить ключ вне `CLIENT_SETTINGS_KEYS`, добавить тест маршрутизации по образцу `agents.resumeInterrupted`. Проверка: `pnpm typecheck` и `pnpm vitest run src/features/settings/__tests__/agents.test.ts src/platform/remoteSettings.test.ts` → типы согласованы, старый файл и явное false разобраны верно.
- [x] 3.2 Прогнать крейты, где менялись типы. Проверка: `cargo nextest run -p ide-core -p ide-workspace` → без падений.
- [x] 3.3 Перед PR. Проверка: `cargo fmt --all --check` и `cargo clippy -p ide-agent -p ide-host -p ide-core -p ide-workspace --all-targets -- -D warnings` → без замечаний.

## 4. Интерфейс: обрезка, хук, компонент

- [x] 4.1 Тесты `src/features/agents/statusline/segments.test.ts` для обрезки поверх `AnsiStream` из `src/ui/ansi.ts`: обрезка до 200 видимых символов по сегментам (граница внутри цветного сегмента сохраняет его стиль), `<b>x</b>` остаётся текстом, OSC 8 вырезан и ссылка видна текстом, `ESC[32m` даёт `var(--ansi-green)`, truecolor `ESC[38;2;r;g;bm` даёт `rgb(r, g, b)`. Проверка: `pnpm vitest run src/features/agents/statusline/segments.test.ts` → падают до реализации.
- [x] 4.2 Реализовать `segments.ts`: `new AnsiStream().parse(text)` и обрезка сегментов до 200 видимых символов; свой разбор ANSI не пишем. Проверка: `pnpm vitest run src/features/agents/statusline/segments.test.ts` → зелёные. Если в коде появились новые регулярные выражения, дополнительно `pnpm vitest run src/platform/webkitCompatibility.test.ts` → зелёные.
- [x] 4.3 Хук `useClaudeStatusline(task)`: запрос при показе, после хода, при смене модели и effort, по `refreshInterval`, троттлинг 5 с, отмена по `RequestId`, без запроса для не-Claude, недоверенного проекта и выключенной галочки. Тесты с фейковыми таймерами для обоих провайдеров Claude: повтор после ошибки, снятие таймера, потеря фокуса, NeedsInput, объединение событий, повторное открытие, поздний ответ после переключения, архив и отзыв доверия. Проверка: `pnpm vitest run src/features/agents/statusline` → зелёные, перерисовка без смены зависимостей запроса не создаёт.
- [x] 4.4 Компонент строки и слот `footer` в `Composer.tsx`; подключение в `session/SessionComposer.tsx`; стили в CSS Modules только токенами. Проверка: `pnpm vitest run src/features/agents/session src/features/agents/composerRedesign.test.tsx` → без падений; тест: нет строки у `codex`.
- [x] 4.5 Доступность: `role="group"`, `aria-label`, тултип, нет в Tab-порядке. Проверка: тест компонента по роли и имени в `pnpm vitest run src/features/agents/statusline`.

## 5. Настройка-галочка: интерфейс и тексты

- [x] 5.1 Группа «Claude Code» на странице Agents › General (`src/features/settings/pages/tools.tsx`), галочка только для глобальной области хоста. Проверка: `pnpm vitest run src/features/settings/__tests__/agents.test.ts` → доступна в пользовательских настройках, проект не может изменить разрешение.
- [x] 5.2 Тексты в `src/platform/locales/text/en.json` и `zh.json`. Проверка: `pnpm vitest run src/platform/locales/textCatalog.test.ts src/platform/i18n.test.ts` → зелёные.
- [x] 5.3 Общие проверки. Проверка: `pnpm typecheck`, `pnpm lint`, `pnpm format:check`, `pnpm knip` → без новых замечаний; `pnpm test`, `pnpm build`, `pnpm e2e` для затронутых сценариев агентов и настроек → тесты проходят, сборка успешна.
- [x] 5.4 Документация: страница про окно агентов в `docs/en/` и `docs/zh/` получает абзац об условиях показа. Проверка: `grep -rn "statusLine" docs/en docs/zh` → абзац в обоих языках.

## 6. Проверка в приложении

- [x] 6.1 `pnpm dev:app`, по `pnpm dev:status` убедиться, что порт MCP наш. Проверка: порт и каталог worktree в отчёте.
- [x] 6.2 В доверенном проекте с тестовым скриптом из критерия проверки proposal (печатает `hostname`, модель и процент контекста, дописывает строку в `/tmp/statusline-count`): строка появляется для native и ACP, `/tmp/statusline-count` растёт после хода и после смены модели. Проверка: скриншоты до и после в `target/verify-statusline/`.
- [x] 6.3 Цветной вывод: 16 базовых цветов, 256 цветов (`ESC[38;5;nm`) и truecolor (`ESC[38;2;r;g;bm`); длинная строка, вывод с `<b>` и OSC 8. Проверка: скриншоты в Islands Light и Islands Dark и в узком окне.
- [x] 6.4 Недоверенный проект, выключенная галочка, падающая команда, зависшая команда, агент Codex. Проверка: строки нет во всех случаях. `/tmp/statusline-count` не растёт при запрете и для Codex. При ошибке и таймауте в журнале есть причина без команды, stdout и stderr.
- [x] 6.5 Клавиатура: Tab не останавливается на строке; фокус композера не сбит после обновления. Проверка: нумерованные скриншоты или запись.
- [ ] 6.6 Удалённый проект на `openidea-server` с тем же тестовым скриптом на сервере. Проверка: в строке хост сервера из `hostname`, растёт `/tmp/statusline-count` на сервере. Отключить галочку на сервере при включённой локальной → `/tmp/statusline-count` на сервере больше не растёт, локальная настройка не изменилась.
      Проверено 2026-12-30 в dev-приложении с контейнером из 2.3, одна часть ожидания не сошлась. Сошлось: строка под композером показывает `oi-remote-verify`, `/tmp/statusline-count` на сервере растёт раз в 5 секунд; при настройке, выключенной на сервере и включённой локально, счётчик стоит (88 → 88 за 20 секунд при окне в фокусе), строки нет. Не сошлось: если снять галочку в настройках окна удалённого проекта, выключается и локальная настройка этой машины (включение так же включает обе). Так IDE пишет все общие настройки хоста из удалённого окна (`src/platform/remote.ts`, маршрут `both`, и тест в `remoteSettings.test.ts`). Локальная настройка не менялась, только когда настройку сервера меняли мимо окна настроек (`remote_invoke settings_set`). Нужно решить: принять это поведение и поправить ожидание задачи или менять код. Снимки в `target/verify-archive-2026-12-30/`: `statusline-remote-on.png`, `statusline-remote-off.png`, `statusline-remote-settings-on.png`.

## 7. Сверка deltas

- [x] 7.1 Сверить `specs/agent-statusline/spec.md` с итогами apply (таймаут, лимиты, перечень полей stdin, ключ настройки) и убрать из текста историю. Проверка: `openspec validate claude-statusline --strict` → valid. Сверено 2026-12-30 с upstream/main 76e24631d. Добавили в spec то, чего там не было: `COLUMNS=80` и `LINES=1`, показ прежней строки при повторном открытии задачи, частоту записи ошибок в журнал, запись галочки из удалённого окна на обе стороны.
- [ ] 7.2 Перед archive. Проверка: `cargo nextest run -p ide-agent -p ide-host -p ide-core -p ide-workspace` → без падений.
      Прогнали 2026-12-30 на upstream/main 76e24631d, macOS: 4944 теста, 4937 прошли, 7 упали, 125 пропущены; на машине в это время шли чужие сборки. Все тесты про statusline прошли. Из семи упавших при перезапуске поодиночке пять прошли хотя бы раз, а два не прошли: `ide-host::integration light_edit_trust::a_loose_java_file_shares_no_workspace_or_build_settings_with_other_folders` и `ide-host::iroh_p2p_desktop serve_mode_pairs_desktop_over_iroh_multiplexes_rpc_and_tcp_and_revokes_cleanly` (`--serve` не создал сокет за 5 секунд). Кода statusline они не касаются, но причину не разбирали и в CI не сверяли.
