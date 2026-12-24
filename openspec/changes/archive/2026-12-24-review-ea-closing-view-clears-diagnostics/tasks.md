# Задачи

Сначала прочитайте `design.md` и `specs/editor-file-diagnostics/spec.md` в этой папке. Папка `openspec/` лежит в основном дереве `/Users/alex/GolandProjects/myopenidea`, в worktree её нет. Код правим только в worktree, каталог `src/editor/lsp`. Rust не меняется. Коммит, push, PR и archive делает координатор.

Вывод падающих и прошедших тестов записывайте в `agent-log.md` этой папки: он пойдёт в PR.

## 1. Рабочее дерево

- [x] 1.1 Из `/Users/alex/GolandProjects/myopenidea`: `git fetch upstream`, затем `git worktree add --no-track -b fix/file-diagnostics-owner .worktrees/file-diagnostics-owner upstream/main`. Проверка: `git -C .worktrees/file-diagnostics-owner branch --show-current` → `fix/file-diagnostics-owner`; `git -C .worktrees/file-diagnostics-owner status --short` → пусто.
- [x] 1.2 Строка `start` на доску `/Users/alex/GolandProjects/myopenidea/.agents-2026-12-22.md` через `>>`: ветка и файлы `diagnostics.ts`, `spelling.ts`, `syntaxErrors.ts`, `fileReferences.ts`, `semantic/cpp/unimplemented.ts`. Проверка: `tail -1` доски → ваша строка.
- [x] 1.3 `pnpm install` в worktree. Проверка: `pnpm vitest run src/editor/lsp` → зелёные до правок.

## 2. Тесты, которые падают до правки

Новый файл `src/editor/lsp/fileDiagnosticsViews.test.ts`. Модуль `./diagnostics` настоящий, в `@/platform/ipc` подменяем `isTauri: () => true` (образец — `spelling.test.ts`). Таймеры поддельные, и до конца проверки их не двигаем, поэтому бэкенд не вызывается. Виды и записи убираем в `afterEach`.

- [x] 2.1 `it.each` по четырём плагинам: опечатки (`rust`), синтаксис (`php`), пути (`html`, источник `"file-references"`), C++ (`cpp`). Создать два `EditorView` с одним путём, положить список через `setFileDiagnostics`, уничтожить первый. `diagnosticsFor(path)` прежний. Уничтожить второй: пусто. Проверка: `pnpm vitest run src/editor/lsp/fileDiagnosticsViews.test.ts` → четыре теста падают после закрытия первого вида.
- [x] 2.2 Смена языка: два вида HTML, расширения в `Compartment`, оба по очереди пересобрать с языком `rust` и новым `unresolvedReferences()`. После первого запись есть, после второго пусто. Проверка: та же команда → падает после первого вида.
- [x] 2.3 Охранный: один вид, пересборка с тем же языком, затем `destroy`. Запись пуста, счётчик не завис: новый вид того же пути, `setFileDiagnostics`, `destroy`, снова пусто. Проверка: та же команда → зелёный до и после.
- [x] 2.4 В `spelling.test.ts`: два вида, проверка прошла, первый закрыт, в `typos` пусто, правка во втором, `settle()`. Записи об опечатке нет. До правки во втором, сразу после закрытия первого, она на месте. Проверка: `pnpm vitest run src/editor/lsp/spelling.test.ts` → новый тест падает.

## 3. Правка

- [x] 3.1 `diagnostics.ts`: `holdFileDiagnostics` из design.md. Проверка: `pnpm typecheck` → без ошибок.
- [x] 3.2 `spelling.ts`, `syntaxErrors.ts`, `fileReferences.ts`: захват после ранних выходов, `release()` в `destroy` последним. Остальные вызовы `setFileDiagnostics(..., [])` в этих файлах не трогать. Проверка: `git grep -n "setFileDiagnostics(.*\[\])" -- src/editor/lsp/spelling.ts src/editor/lsp/syntaxErrors.ts src/editor/lsp/fileReferences.ts` → остались только `clear` в `spelling.ts` и ветка с сервером в `syntaxErrors.ts`.
- [x] 3.3 `semantic/cpp/unimplemented.ts`: то же в конструкторе и `destroy`, для `path === null` захвата нет. Проверка: `pnpm vitest run src/editor/lsp/fileDiagnosticsViews.test.ts src/editor/lsp/semantic/cpp` → зелёные.
- [x] 3.4 Моки: добавить `holdFileDiagnostics` в `syntaxErrors.test.ts` (`() => () => {}`). Найти остальные: `git grep -n 'vi.mock(".*diagnostics"' -- src`. Проверка: `pnpm vitest run src/editor src/features` → зелёные.

## 4. Проверка в приложении

Приложение собирает Rust, поэтому сборка идёт под `heavy-build` на доске `/Users/alex/GolandProjects/myopenidea/.agents-2026-12-22.md`: дождаться, пока свободен, `lock`, после запуска приложения `unlock`. Как запускать и снимать экран, написано в `.agents/skills/verify/SKILL.md`. Порт берите из `pnpm dev:status` и передавайте `appIdentifier` в каждом вызове. Другие приложения не останавливать.

- [x] 4.1 До правки: временно убрать правку пяти файлов кода: `git diff -- <пять файлов> > /tmp/file-diagnostics-owner/fix.patch`, `git apply -R` этого файла, после снимков `git apply`. `git stash` не использовать: он общий для всех worktree. Открыть файл с опечаткой в комментарии, Split, дождаться подчёркивания в обеих панелях, закрыть одну. Проверка: скриншоты `/tmp/file-diagnostics-owner/before-1.png` и `before-2.png` → во втором подчёркивания нет.
- [x] 4.2 После правки те же шаги с тем же размером окна. Проверка: `after-1.png`, `after-2.png` → подчёркивание осталось.
- [x] 4.3 Исправить опечатку в оставшейся панели, вернуть, закрыть последнюю вкладку. Проверка: подчёркивание исчезает и появляется после паузы; после закрытия опечатки файла нет в Problems.
- [x] 4.4 Остановить своё приложение. Проверка: `pnpm dev:status` → в этом worktree ничего не запущено. Если приложение не поднялось, записать причину в `agent-log.md` и не отмечать 4.1–4.3.

## 5. Проверки перед сдачей

- [x] 5.1 Проверка: `pnpm typecheck`, `pnpm lint`, `pnpm format:check`, `pnpm knip`, каждая отдельно → без ошибок.
- [x] 5.2 Полный прогон под `heavy-build`. Проверка: `pnpm test`, затем `pnpm build` → зелёные. Если упал чужой тест, повторить его отдельно на чистом `upstream/main` и записать результат. Отдельного e2e на эти диагностики нет.
- [x] 5.3 Сверить `specs/editor-file-diagnostics/spec.md` с тем, что получилось. Расхождения записать в `agent-log.md`, спеку без координатора не менять. Проверка: из основного дерева `openspec validate review-ea-closing-view-clears-diagnostics --strict` → valid.
- [x] 5.4 Строка `done` на доску. В отчёте: diff по файлам, вывод тестов до и после, пути к скриншотам, отклонения. Проверка: `git -C .worktrees/file-diagnostics-owner status --short` → только файлы из `src/editor/lsp`, ничего не закоммичено.
