# Tasks

## 1. Ветка и тест, который падает

- [ ] 1.1 Завести от `upstream/main` отдельный worktree: `git worktree add --no-track -b fix/agent-review-stale-hunks .worktrees/agent-review-stale-hunks upstream/main`, в нём `pnpm install`. Основную копию с `fork-tooling` не переключать. Проверка: `git -C .worktrees/agent-review-stale-hunks branch -vv` → ветка `fix/agent-review-stale-hunks` без upstream; `grep -n "queuedFile(path)) this.schedule" src/features/agents/review/editor.ts` → условие на месте, в upstream его ещё не исправили.
- [ ] 1.2 В `src/features/agents/review/editor.test.ts` добавить тесты через `DocumentManager`, `EditorSlot` и `releaseKeptViews()` (образец `src/features/debugger/__tests__/breakpointReload.test.ts`) при включённой `reviewEdits`: вид уничтожен и очередь опустела; настройку выключили, а в очереди ждёт другой файл; файл вернулся в очередь с другими кусками. В первых двух ждём, что кусков и полной панели нет, в третьем видны новые куски. Проверка: `pnpm vitest run src/features/agents/review/editor.test.ts` → первые два теста падают, в них остался кусок; третий и старые тесты проходят. Вывод сохранить для PR.
- [ ] 1.3 В `e2e/agentInlineReview.spec.ts` добавить сценарий: `reviewEdits` включена, файл с куском открыт, открыты ещё десять файлов, выполнено `agents.review.keepAll`, первый файл открыт снова, подсветки и панели нет. Проверка: `pnpm e2e e2e/agentInlineReview.spec.ts -g "<имя теста>"` → падает в Chromium и WebKit, на панели `0 of 0 Files`.

## 2. Фикс

- [ ] 2.1 В конструкторе `ReviewFetcher` (`src/features/agents/review/editor.ts`) вызывать `this.schedule(30)` без условия. Комментарий в одну строку: состояние могло пережить прежний вид, и его куски могли уйти из очереди. Проверка: `pnpm vitest run src/features/agents/review` → проходят все тесты, включая 1.2 и «asks the backend nothing, until a file is queued or the option is switched on».
- [ ] 2.2 Прогнать сценарии ревью в браузере. Проверка: `pnpm e2e e2e/agentInlineReview.spec.ts` → проходят все, включая 1.3, в Chromium и WebKit.

## 3. Проверка в приложении и доказательства для PR

- [ ] 3.1 Снять состояние до фикса в приложении, собранном без правки 2.1: настройка «Review edits in the editor» включена, агент в Accept edits изменил два файла, первый открыт, за ним открыты ещё девять, в последнем вызвано Keep All Agent Changes, снова открыт первый. Проверка: `pnpm tauri dev`, `pnpm dev:status`, управление через Tauri MCP → видны подсветка и `0 of 0 Files`, Keep All и Keep File ничего не меняют. Снимки в Islands Light и Islands Dark хранить вне репозитория.
- [ ] 3.2 Повторить 3.1 с фиксом при том же размере окна. Проверка: те же команды → в первом файле нет подсветки и панели, текст файла не изменился. Снимки в обеих темах в том же состоянии.
- [ ] 3.3 С фиксом проверить соседние случаи: файл открыт в двух группах; настройка выключена, пока ждёт другой файл (в первом файле короткая панель Next File без Keep и Undo); файл, который всё ещё в очереди, после вытеснения показывает свои куски, Keep и Undo работают; узкий редактор 320 px. Проверка: `pnpm tauri dev` через Tauri MCP → всё перечисленное так, результат по каждому пункту записан в журнал.
- [ ] 3.4 Прогнать проверки CI для фронтенда по одной. Проверка: `pnpm typecheck`, `pnpm lint`, `pnpm format:check`, `pnpm knip`, `pnpm test`, `pnpm build` → проходят. Rust, `src/bindings.ts` и каталоги текстов не менялись: `git diff --stat upstream/main` показывает только `editor.ts`, `editor.test.ts` и `e2e/agentInlineReview.spec.ts`.
- [ ] 3.5 Подготовить текст PR на английском в `pr-drafts/agent-review-stale-hunks.md` на `fork-tooling`, по `.github/pull_request_template.md` и скиллу `pr`: причина, вывод теста до и после, места для снимков до и после в двух темах, шаги из 3.1, сдвиг строки из раздела «Risks» design.md как известное поведение. Пуш и PR делает пользователь. Проверка: прочитать файл → заполнены «What and why» и «How it was verified», все результаты получены на последнем коммите ветки.

## 4. Сверка перед архивированием

- [ ] 4.1 Deltas нет, поэтому сверить итог с requirement «Панель ревью» и scenario «Последний кусок обработан» и «Коммит всего файла» в `openspec/specs/agent-inline-review/spec.md`. Если при apply выяснилось поведение, о котором спека молчит, убрать `skip_specs` и написать delta. Проверка: `openspec validate agent-review-stale-hunks --strict` → изменение валидно.
