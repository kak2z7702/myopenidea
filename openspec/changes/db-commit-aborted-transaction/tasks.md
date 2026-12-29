# Задачи

Код меняем только в `.worktrees/db-commit-aborted`, ветка `fix/db-commit-aborted-transaction`. Команды запускаем оттуда.

Перед каждой сборкой, прогоном cargo, полным прогоном фронтенда и запуском приложения читаем сегодняшнюю и вчерашнюю доску `.agents-YYYY-MM-DD.md` в корне основного дерева. Если `heavy-build` свободен, дописываем через `>>` строку `lock`, после работы `unlock`. Тяжёлые проверки запускаем по одной.

Коммит только по просьбе пользователя. Push и PR делает пользователь.

PostgreSQL для тестов и приложения, `<порт>` любой свободный:

`docker run -d --rm --name oi-db-commit-aborted -e POSTGRES_USER=console_fixture -e POSTGRES_DB=console_fixture -e POSTGRES_HOST_AUTH_METHOD=trust -p 127.0.0.1:<порт>:5432 postgres:16`

Тест `console_transactions_have_independent_commit_stop_and_release` создаёт таблицу и не удаляет её, поэтому перед повторным прогоном контейнер пересоздаём.

## 1. Ребейз, снимки «до» и падающие тесты

- [x] 1.1 Обновить `upstream/main` и перенести на него ветку вместе с незакоммиченным тестом. Проверка: `git fetch upstream && git rebase --autostash upstream/main && git branch --show-current && git status --short` → конфликтов нет, ветка `fix/db-commit-aborted-transaction`, изменён только `crates/ide-db/tests/integration/pg_console_transactions.rs`.
- [x] 1.2 Установить зависимости и сверить с новым кодом места из `design.md`: они могли сдвинуться. Проверка: `pnpm install --frozen-lockfile && git grep -nE "fn finish_manual|fn end_read_only|pub\(super\) async fn finish|function finishTransaction" -- crates/ide-db/src src/features/database/store.ts` → установка без ошибок, четыре места найдены.
- [x] 1.3 Снять «до» в приложении без фикса: прерванная транзакция (`drop table customers`, ошибка `42P01`, Commit) и повторный Commit (`UNIQUE DEFERRABLE INITIALLY DEFERRED`, вставка `(1), (1)`, Commit дважды). Каждый сценарий в Islands Light, Islands Dark и в узком окне, размеры окна записать. После снимков остановить `pnpm dev:app` вместе с приложением и снять `lock`. Проверка: `pnpm dev:app`, `pnpm dev:status`, снимки через Tauri MCP, затем `ls ~/openidea-evidence/db-commit-aborted-transaction/before` → шесть снимков, в Output видно «Transaction committed», `psql` показывает нетронутую `customers` и 0 строк во второй таблице; `pnpm dev:status` не показывает приложений этого worktree, на доске есть `unlock`.
- [x] 1.4 В `ide-db` добавить `DbTransactionOutcome` и новые сигнатуры из решения 1, логику оставить прежней: любой успешный commit даёт `Committed`, rollback даёт `RolledBack`. Проверка: `cargo test -p ide-db --no-run` → собирается.
- [x] 1.5 В `pg_console_transactions.rs` заменить `console_commit_after_failed_commit_reports_success` на тест с ожидаемым поведением: первый commit возвращает ошибку с `23505`, второй `NoTransaction`, в таблице 0 строк. Добавить тесты: прерванная транзакция (`RolledBack`, таблица на месте, следующая команда в консоли проходит) и точка сохранения (вставка, `SAVEPOINT s`, упавший `SELECT * FROM missing`, успешный `ROLLBACK TO SAVEPOINT s`, commit: `Committed`, вставка на месте). Ещё один тест: `SELECT 1/(20-n) FROM generate_series(1,20) n` с лимитом 10 проходит с `has_more`, commit возвращает ошибку с `22012`. Он проходит и без фикса, это защита от регрессии. Проверка: `RUST_MIN_STACK=67108864 OPENIDEA_PG_CONSOLE_PORT=<порт> cargo test -p ide-db --test integration pg_console_transactions -- --ignored` → повторный commit и прерванная транзакция падают на исходе, остальные проходят.
- [x] 1.6 Добавить тесты `ide-db` без внешнего сервера. В `tests/integration/sqlite.rs`: commit без транзакции в ручном режиме и commit источника не в ручном режиме дают `NoTransaction`, commit после вставки даёт `Committed`. В тестах `conn.rs` на поддельном сервере: ошибка на `SET search_path` после `COMMIT` даёт `Committed`, и следующая команда открывает новое соединение. Проверка: `cargo test -p ide-db` → новые тесты падают, кроме `Committed` после вставки, старые проходят.
- [x] 1.7 Добавить тесты фронтенда в `src/features/database/results-view.test.tsx`:
  - commit с `rolledBack` и с `noTransaction`: строка ошибки в Output, нет «Transaction committed», уведомление «Cannot commit», признак снят, `finishTransaction` вернул `false`;
  - ошибка первого commit оставляет признак, повторный с `noTransaction` его снимает;
  - `setManualCommit` на Auto и `rebindConsole` с выбором Commit останавливаются при обоих исходах, повтор проходит без вопроса;
  - commit с `null` и с `committed` успешен;
  - rollback с `noTransaction` успешен.
    Проверка: `pnpm vitest run src/features/database/results-view.test.tsx` → тесты на `rolledBack` и `noTransaction` при commit падают, тесты на успех и прежние проходят.

## 2. Бэкенд

- [x] 2.1 В `ide-db` реализовать в `Held::finish_manual` проверку перед `COMMIT` и выбор исхода, в том числе после `end_read_only` (решения 2 и 3). Сигнатуру `end_read_only` не менять. В комментарии объяснить, почему проверяем заранее: сервер отвечает на `COMMIT` прерванной транзакции без ошибки. Проверка: `RUST_MIN_STACK=67108864 OPENIDEA_PG_CONSOLE_PORT=<порт> cargo test -p ide-db --test integration pg_console_transactions -- --ignored` → тест прерванной транзакции проходит, тест повторного commit ещё падает.
- [x] 2.2 В `ide-db` изменить `ManualSession::finish` и `DbManager::finish_transaction` (решения 4 и 5). Ветку Snowflake и ошибки при rollback оставить. Проверка: `cargo test -p ide-db`, затем на новом контейнере команда из 2.1 → всё проходит.
- [x] 2.3 В `pooler_manual` (`crates/ide-db/tests/integration/postgres.rs`) проверить исходы режима `PgReadOnly::Transaction`: `Committed` и `RolledBack` для удержанной транзакции, `NoTransaction` при commit после ошибки в команде. Проверка: `cargo test -p ide-db --test integration --no-run` → собирается. Прогон необязательный: с локальным PgBouncer 1.24 `OPENIDEA_TEST_PGBOUNCER=<host:port:user:password> cargo test -p ide-db --test integration transaction_pooler`. Без переменной тест молча пропускается, поэтому без PgBouncer записать в журнал «не прогоняли».
- [x] 2.4 В `ide-host` вернуть исход из `db_finish_transaction` и `db_finish_console_transaction`. В `tests/integration/rpc.rs` проверить ответ через JSON-RPC на SQLite: `"committed"` после вставки, `"noTransaction"` без транзакции. Проверка: `cargo test -p ide-host` → проходит.
- [x] 2.5 В тесте `postgres_console_commands_keep_commit_result_reads_and_release_scoped` (`crates/ide-host/src/ops/db.rs`) проверить исход `Committed`. Проверка: на новом контейнере `RUST_MIN_STACK=67108864 OPENIDEA_PG_CONSOLE_PORT=<порт> cargo test -p ide-host postgres_console_commands -- --ignored` → проходит.

## 3. Фронтенд

- [x] 3.1 Перегенерировать привязки. Проверка: `pnpm gen:bindings && git diff --stat src/bindings.ts src-tauri/tests/commands.snap` → в `bindings.ts` появился `DbTransactionOutcome`, обе команды возвращают его.
- [x] 3.2 Изменить `finishTransaction` в `store.ts` и добавить тексты в `text/en.json` и `text/zh.json` (решения 6 и 7). Исправить моки, которые возвращают `null` там, где это не проверка старого сервера. Проверка: `pnpm vitest run src/features/database/results-view.test.tsx src/features/database/dropTableSelection.test.tsx src/platform/locales src/platform/i18n.test.ts` → всё проходит.
- [x] 3.3 В `e2e/postgresConsoleTransactions.spec.ts` добавить сценарий: команда возвращает `rolledBack`, после Commit видно уведомление «Cannot commit», кнопки Commit и Roll Back неактивны. В прежнем сценарии вернуть `committed`. Проверка: `pnpm e2e e2e/postgresConsoleTransactions.spec.ts` → проходит.

## 4. Проверки перед PR

- [x] 4.1 Формат и clippy. Проверка: `cargo fmt --all --check`, затем `cargo clippy --workspace --all-targets -- -D warnings` → без замечаний.
- [x] 4.2 Тесты Rust. Проверка: `cargo nextest run --workspace` → всё проходит, `git diff` привязок после прогона не изменился.
- [x] 4.3 Статические проверки фронтенда. Проверка: `pnpm typecheck`, `pnpm lint`, `pnpm format:check`, `pnpm knip` → без ошибок.
- [x] 4.4 Тесты и сборка фронтенда. Проверка: `pnpm test`, затем `pnpm build` → всё проходит.
- [x] 4.5 E2E базы данных. Проверка: `pnpm e2e $(git grep -l "features/database" -- e2e)` → всё проходит.

## 5. Живая проверка с фиксом

Снимки кладём в `~/openidea-evidence/db-commit-aborted-transaction/after`: вне репо и вне `/tmp`, который очищается.

- [x] 5.1 Перезапустить приложение, чтобы бинарь был с фиксом, и повторить оба сценария из 1.3 в тех же темах и размерах окна. Проверка: `pnpm dev:app`, снимки через Tauri MCP → шесть снимков; в Output строка ошибки, есть уведомление «Cannot commit», кнопки неактивны, «Transaction committed» нет; в узком окне текст не ломает вёрстку.
- [x] 5.2 Проверить обычную работу: Commit рабочей транзакции, Commit после упавшего `SELECT * FROM missing` и успешного `ROLLBACK TO SAVEPOINT`, Roll Back. Проверка: действия в приложении и `psql` → «Transaction committed» и «Transaction rolled back» на своих местах, данные в базе им соответствуют.
- [x] 5.3 Прервать транзакцию ошибкой и переключить консоль на Tx: Auto, в вопросе выбрать Commit; затем то же при смене источника. Проверка: действия в приложении, пронумерованные снимки → переход остановлен, показано «Cannot commit», повторный переход проходит без вопроса.
- [x] 5.4 Проверить находку про точку сохранения из раздела «Вне объёма» на локальном PostgreSQL: в консоли с Tx: Manual выполнить по одной `CREATE TABLE sp (id int)`, `SAVEPOINT s`, `ALTER TABLE missing ADD c int`, `ROLLBACK TO SAVEPOINT s`. Баг не чинить, issue не заводить. Проверка: действия в приложении и `log_statement = 'all'` в контейнере → в журнале записано, ушёл ли `ROLLBACK TO SAVEPOINT` на сервер и что показал Output; если баг подтвердился, шаги, версия PostgreSQL и вывод переданы основной сессии для отдельного issue.
- [x] 5.5 Остановить своё приложение и dev-сессию, удалить контейнер, снять `lock`. Проверка: `pnpm dev:status`, `docker ps -a --filter name=oi-db-commit-aborted` → процессов этого worktree и контейнера нет, последняя наша запись о `heavy-build` на доске `unlock`.

Необязательно, если пользователь даст удалённый хост: прерванная транзакция через новый `openidea-server` показывает «Cannot commit», успешный Commit через выпущенную версию без исхода показывает «Transaction committed». Без хоста записать в журнал «не проверяли»: разбор пустого ответа закрывает тест из 1.7, ответ сервера тест из 2.4.

## 6. Сверка deltas

- [x] 6.1 Сверить `specs/database-transactions/spec.md`, `proposal.md` и `design.md` с итогами apply: сценарии совпадают с поведением, непроверенное названо, истории правок в спеке нет. Проверка: `openspec validate db-commit-aborted-transaction --strict` → valid.
- [ ] 6.2 Перед archive прогнать crates, в которых менялся код. Проверка: `cargo nextest run -p ide-db`, затем `cargo nextest run -p ide-host` → всё проходит.
