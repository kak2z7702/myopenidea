# Tasks

Код пишем в отдельном worktree от `upstream/main`, не в `fork-tooling`. Перед каждой группой читать доску агентов (`.agents-YYYY-MM-DD.md` в корне основного дерева).

## 1. Ветка и воспроизведение

- [x] 1.1 Создать worktree без upstream-трекинга: `git -C /Users/alex/GolandProjects/myopenidea fetch upstream && git -C /Users/alex/GolandProjects/myopenidea worktree add --no-track -b fix/http-highlight-mode-cache .worktrees/http-highlight upstream/main`, затем `pnpm install` в нём. Проверка: `git -C .worktrees/http-highlight branch -vv` → ветка `fix/http-highlight-mode-cache` без `[upstream/…]` и `[origin/…]`; `git -C .worktrees/http-highlight branch --show-current` → `fix/http-highlight-mode-cache`.
- [x] 1.2 Тест «Markdown раньше .http» в `src/editor/core/cm/languages.test.ts` по design.md, решение 3: регистрирует `httpLanguageDescription`, загружает `fencedCodeMode("http")`, затем `loadSupport(findLanguageDescription("HTTP", "/p/requests.http")!)` и ждёт `support.language === httpLanguage`; снятие регистрации в `finally`. Проверка: `pnpm vitest run src/editor/core/cm/languages.test.ts -t "http"` без фикса → тест падает (язык — старый режим `HTTP`). Вывод падения сохранить для PR.
- [x] 1.3 Тест «HTTP-клиент запущен позже»: загрузить `findLanguageDescription("HTTP", "/p/a.http")` до регистрации, потом зарегистрировать режим и проверить, что `loadSupport` для режима HTTP-клиента отдаёт `httpLanguage`. Проверка: та же команда без фикса → тест падает.
- [x] 1.4 Скриншоты «до» в приложении. Подготовить проект вне репо (`/tmp/http-highlight-repro`): `README.md` с блоком ` ```http ` (`GET https://example.com/orders`) и `requests.http`, который начинается с `# список заказов`, затем `GET https://example.com/orders`, заголовок `Content-Type: application/json` и JSON-тело. Запустить `pnpm tauri dev` в worktree (порт MCP — по `pnpm dev:status`, `appIdentifier` передавать явно), открыть проект, сначала `README.md`, потом `requests.http`. Снять `requests.http` в Islands Light и Islands Dark при одном размере окна (скилл `verify`, Tauri MCP). Проверка: на скриншотах первая строка красная, строки запроса и заголовка раскрашены старым режимом как заголовки, JSON-тело без подсветки. Скриншоты не коммитить.

## 2. Фикс

- [x] 2.1 В `src/editor/core/cm/languages.ts` перевести кеш `supports` на ключ-объект: `Map<LanguageDescription, Promise<LanguageSupport | null>>`, в `loadSupport` — `supports.get(desc)`, `supports.set(desc, p)`, `supports.delete(desc)`. Больше ничего в файле не менять. Проверка: `pnpm vitest run src/editor/core/cm/languages.test.ts` → все тесты файла проходят, включая 1.2 и 1.3.
- [x] 2.2 Прогнать тесты, которые трогают `loadSupport` и модель документа. Проверка: `pnpm vitest run src/editor/core/model/document-open-latency.test.ts src/editor/core/model/documentLanguage.test.ts src/editor/core/model/document.test.ts src/editor/core/cm/markdown.test.ts src/test/syntax.test.ts` → без падений.

## 3. Проверки фронтенда из CLAUDE.md

Длинные команды — по одной, не цепочкой (лимит 10 минут на вызов).

- [x] 3.1 Проверка: `pnpm typecheck` → без ошибок.
- [x] 3.2 Проверка: `pnpm lint` → без ошибок.
- [x] 3.3 Проверка: `pnpm format:check` → без замечаний (если есть — `pnpm exec oxfmt` на изменённые файлы и повторить).
- [x] 3.4 Проверка: `pnpm knip` → без новых замечаний.
- [x] 3.5 Проверка: `pnpm test` → весь набор проходит (идёт несколько минут; фильтр через `pnpm test -- <path>` не работает).
- [x] 3.6 Проверка: `pnpm build` → сборка без ошибок.
- [x] 3.7 e2e подсветки и Markdown. Проверка: `pnpm e2e e2e/httpHighlight.spec.ts e2e/markdownLivePreview.spec.ts` → проходят. Новых текстов в каталоге и токенов нет, поэтому `textCatalog.test.ts`, `i18n.test.ts` и `pnpm gen:theme-docs` не нужны; Rust не меняется.

## 4. Доказательства для PR

- [x] 4.1 Скриншоты «после» в том же проекте, том же порядке открытия (`README.md`, затем `requests.http`) и том же размере окна, в Islands Light и Islands Dark. Проверка: `#` — цвет комментария, `GET` — ключевого слова, URL — ссылки, заголовок и JSON подсвечены так же, как при открытии `requests.http` первым. Скриншоты не коммитить.
- [x] 4.2 Остановить только свой `pnpm tauri dev` этого worktree (без `pkill` по имени процесса). Проверка: `pnpm dev:status` в worktree → запущенных экземпляров нет.
- [x] 4.3 Черновик описания PR по `.github/pull_request_template.md`, по-английски: «What and why» — 2–4 предложения о симптоме и причине (кеш по имени склеивал режим HTTP-клиента и старый режим `HTTP`); «How it was verified» — команды из групп 2–3 с результатами, вывод падения тестов 1.2/1.3 на `upstream/main`, пары скриншотов до/после для обеих тем, что проверили по соседним путям (`language=http`, мобильная сборка — тестом). Без `Closes #` (issue нет и не нужен, design.md). В конце — строка `🤖 Generated with [Claude Code](https://claude.com/claude-code)`. Проверка: текст отдан пользователю; на GitHub ничего не публикуем, PR открывает пользователь.
- [x] 4.4 Коммит в `fix/http-highlight-mode-cache` — только по команде пользователя, `git push` и `gh pr create` не выполнять. Проверка перед коммитом: `git branch --show-current` → `fix/http-highlight-mode-cache`; в отчёте назвать ветку, её upstream (`git branch -vv`, ожидается пусто) и команду первого пуша `git push -u origin fix/http-highlight-mode-cache`.

## 5. Сверка спеки

- [x] 5.1 Сверить `specs/http-file-highlighting/spec.md` с итогами apply: сценарии совпадают с тем, что проверили тестами и скриншотами (`language=http` — разовым vitest-тестом, в репозиторий не входит; мобильный сценарий — только тестом 1.3); сценарий с `language=http` остаётся только если код `language=` есть в ветке PR. Проверка: `openspec validate http-highlight-mode-cache --strict` → valid.
