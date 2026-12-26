# Задачи

Сначала прочитайте `proposal.md` и `design.md`. Условие в design уже, чем в proposal, делаем по design. Папка change лежит в основном дереве `/Users/alex/GolandProjects/myopenidea`, в worktree её нет. Код правим только в worktree `/Users/alex/GolandProjects/myopenidea/.worktrees/rv-inherit` (ветка `fix/inheritance-markers-on-save`), команды запускаем из его корня. Push, PR и archive агент не делает.

Вывод тестов до правки и после и таблицу замера записывайте в `agent-log.md` этой папки. Номера строк съезжают, ищите по именам функций. Долгие прогоны и замеры идут под `heavy-build` на доске агентов.

## 1. Тесты, которые падают до правки

- [x] 1.1 Проверить ветку, доску и базу, поставить зависимости. Проверка: `git branch --show-current` выводит `fix/inheritance-markers-on-save`; `git status --short` пуст; на доске нет чужого `lock` на `src/editor/navigation`; `pnpm install --frozen-lockfile` проходит; `git diff 772d08c8d HEAD -- src/editor/navigation/implementationGutter.ts src/editor/lsp/implementationLens.ts src/editor/navigation/recursionGutter.ts src/editor/navigation/inheritanceGraph.ts` пуст. Если не пуст, остановиться и сверить design.
- [x] 1.2 В `lineMarkers.test.ts` добавить тесты на двух открытых документах A и B с настоящими `implementationGutter` и счётчиком позиций в `lsp_implementations`:
  - сохранение A как `modified`: A не спрашивает ничего, B спрашивает своё;
  - то же, когда сохранение пришло как `created`;
  - сохранение посреди прохода после правки A: запросы A не повторяются;
  - сохранение A после ухода на другую вкладку (редактор снят с регистрации): A не спрашивает ничего.

  Проверка: `pnpm vitest run src/editor/navigation/lineMarkers.test.ts`: падают ровно эти четыре теста, A спрашивает заново. Вывод в `agent-log.md`.
- [x] 1.3 В `implementationLens.test.ts` добавить тест: после `fsChanged` о своём файле линза не спрашивает ничего, после `fsChanged` о другом файле спрашивает. Проверка: `pnpm vitest run src/editor/lsp/implementationLens.test.ts`: новый тест падает на первой половине.
- [x] 1.4 В `recursionGutter.test.ts` добавить тест: `fsChanged` только о своём файле не вызывает `lspGotos`, о своём и чужом вместе вызывает. Проверка: `pnpm vitest run src/editor/navigation/recursionGutter.test.ts`: новый тест падает на первой половине.
- [x] 1.5 Добавить в `lineMarkers.test.ts` тесты, которые проходят и до правки, и после:
  - настоящий новый файл, изменённый закрытый файл и удалённый файл сбрасывают ответы A и B;
  - A и закрытый файл в одном событии сбрасывают ответы A и B;
  - поправили A, потом B, сохранили одним событием: оба спрашивают заново;
  - `fsChanged` об A, затем внешняя правка текста A: A спрашивает заново;
  - в `a.py` к `class A` дописали `class B(A)` и сохранили: у `A` появляется маркер.

  Проверка: та же команда, что в 1.2: эти тесты зелёные.

## 2. Правка

- [x] 2.1 Внести правку из раздела «Правка» в design. `fillShared` из прототипа не переносить. Проверка: команды из 1.2, 1.3 и 1.4: все тесты зелёные.
- [x] 2.2 Прогнать соседние тесты. Проверка: `pnpm vitest run src/editor/navigation src/editor/lsp/implementationLens.test.ts`: зелёные.

## 3. Проверки фронтенда и коммит

Команды запускаем по одной.

- [x] 3.1 Проверка: `pnpm typecheck`, `pnpm lint`, `pnpm format:check`, `pnpm knip`: без ошибок.
- [x] 3.2 Проверка: `pnpm test`: зелёные. Упавший тест перезапустить отдельно и проверить на upstream/main, результат записать в `agent-log.md`.
- [x] 3.3 Проверка: `pnpm build`: сборка проходит.
- [x] 3.4 Проверка: `pnpm e2e e2e/gutterIconsLayout.spec.ts e2e/codeLensLayout.spec.ts e2e/pluginMarkerIcons.spec.ts`: зелёные.
- [x] 3.5 Коммит `perf(navigation): keep a saved document's inheritance markers`, если пользователь разрешил коммитить. Проверка: перед ним `git branch --show-current` выводит `fix/inheritance-markers-on-save`; `git show --stat HEAD` содержит только файлы из design и три файла тестов.

## 4. Замер на финальной версии

Стенд временный: описание в `/tmp/lsp-bench/README.md`, скрипты в `/tmp/rv-measure-inherit/scripts`. Если каталогов уже нет, остановиться и спросить.

- [x] 4.1 Сделать копию `run.sh`, в которой `cd` ведёт в `.worktrees/rv-inherit`. Файлы для открытия по-прежнему берём из `.worktrees/rv-measure`, чтобы проект для сервера был одним и тем же. Проверка: `git -C .worktrees/rv-measure status --short` (из основного дерева) пуст до и после замера.
- [x] 4.2 Снять число запросов, время прохода и CPU сервера после сохранения на `document.ts` и `api.ts` (vtsls) и `URL.java` (java-analyzer): сначала на базе ветки без правки, потом на её последнем коммите. Аргументы и якоря взять из `batch4.sh`, повторов не меньше трёх. Проверка: в строке `save` до правки числа близки к таблице в proposal, после правки 0 запросов; строка `edit` в пределах разброса не изменилась. Факт: на `URL.java` строка `edit` выросла (396 → 409 запросов), причина в `agent-log.md`.
- [x] 4.3 Записать таблицу, хеши и условия в `agent-log.md`, убрать `zzInherit.test.ts` из worktree. Проверка: `git status --short` пуст.

## 5. Живая проверка в приложении

По скиллу `verify`, через Tauri MCP. Приложение запускаем из worktree ветки, запросы считаем по `lsp_implementations` в IPC-мониторе.

- [x] 5.1 TypeScript, открыты два файла рядом: поправить A, дождаться маркеров, сохранить. Проверка: для A 0 вызовов, B спрашивает своё, маркеры и линзы A те же.
- [x] 5.2 Поправить A и сразу уйти на другую вкладку, потом вернуться. Проверка: после возврата маркеры верны; число вызовов записано.
- [x] 5.3 Добавить в A класс, который реализует интерфейс из B, и сохранить. Проверка: в B число реализаций выросло.
- [x] 5.4 Изменить открытый A снаружи: один раз без несохранённых правок, один раз с ними. Проверка: в первом случае текст и маркеры обновились; во втором показан конфликт, маркеры соответствуют буферу, после загрузки версии с диска обновились.
- [x] 5.5 Python: дописать наследника в тот же файл и сохранить. Проверка: маркер появился.
- [x] 5.6 Rust: сохранить файл без новых изменений. Проверка: полный проход после сохранения не запускается. Java на jdtls из задачи убрали, см. «Итог» в design.md.
- [x] 5.7 Остановить своё приложение. Проверка: `pnpm dev:status` не показывает сессий этого worktree.

## 6. Текст PR

- [x] 6.1 Заполнить черновик PR в `design.md` результатами из `agent-log.md`. Проверка: в черновике не осталось угловых скобок с пропусками; разделы совпадают с `.github/pull_request_template.md`; строка «No visible change» на месте.
- [x] 6.2 Если код поменялся после группы 4, повторить группы 3 и 4. Проверка: хеш в тексте PR совпадает с `git log -1 --format=%h`.

## 7. Перед archive

- [x] 7.1 Deltas нет. Сверить `design.md` с тем, что получилось. Проверка: из основного дерева `openspec validate review-eb-inheritance-cache-bump --strict` проходит.
