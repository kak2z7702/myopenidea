# Задачи

Перед началом прочитайте `design.md` и `specs/plugin-output-tabs/spec.md`. Код только во фронтенде: `src/features/plugins/views/logEditor.tsx`, новый `views/outputDiff.ts`, тесты и новый e2e. Push, PR и archive делает координатор.

Тяжёлые команды (`pnpm build`, `pnpm tauri dev`, `pnpm dev:app`, полный `pnpm test`, cargo) — только под `lock heavy-build` на доске `/Users/alex/GolandProjects/myopenidea/.agents-2026-12-22.md`. Сначала дождитесь, пока чужой lock снимут; строку `lock` пишите один раз, после работы — `unlock`.

## 1. Рабочее дерево

- [x] 1.1 Из `/Users/alex/GolandProjects/myopenidea`: `git fetch upstream`, затем `git worktree add --no-track -b fix/plugin-output-selection .worktrees/plugin-output-selection upstream/main`. Проверка: `git -C .worktrees/plugin-output-selection branch --show-current` → `fix/plugin-output-selection`.
- [x] 1.2 `pnpm install` в worktree; дальше все команды оттуда. Записать `start` на доску. Проверка: `pnpm vitest run src/features/plugins/__tests__/logEditor.test.tsx` → зелёный до правок.

## 2. Тесты, которые падают до правки

В `src/features/plugins/__tests__/logEditor.test.tsx`, новый `describe("plugin output tabs")`. Данные вкладки — как в тесте «shows output channel snapshots…», редактор брать через `EditorView.findFromDOM`, записи — `act(() => setPluginOutput(...))`. Перед каждым тестом `usePluginOutput.setState({ channels: new Map() })`.

- [x] 2.1 Выделить `first`, дописать в тот же канал → `state.selection.main` прежний, текст полный. Проверка: `pnpm vitest run src/features/plugins/__tests__/logEditor.test.tsx` → падает, выделение свёрнуто.
- [x] 2.2 Две вкладки, каналы `a` и `b`; выделить в `a`, записать в `b` → `view.state` вкладки `a` — тот же объект, что до записи. Проверка: та же команда → падает.
- [x] 2.3 Повторный `revealOutput`: `rerender` с новым объектом `data` того же канала → выделение прежнее. Проверка: та же команда → падает.
- [x] 2.4 Охранные, зелёные до и после: `setPluginOutput(…, "")` очищает вкладку, следующая запись видна без старого текста; `rerender` с другим каналом и другим заголовком показывает только его текст; Clear, затем запись в свой канал показывает весь канал. Проверка: та же команда → зелёные.

## 3. Правка

- [x] 3.1 `views/outputDiff.ts` по разделам 1–3 `design.md`. Комментарии — почему позиции нельзя брать из сырого текста и почему ограничено число попыток. Проверка: `pnpm typecheck` → без ошибок.
- [x] 3.2 `src/features/plugins/__tests__/outputDiff.test.ts`. В каждом случае применить правки к `EditorState` и проверить `doc.eq(state.toText(next))`. Случаи: `shown === null`; без изменений → `null`; дописывание; очистка; срез начала при тексте 1 МиБ (правок две, полной замены нет); лог из одинаковых строк; `\r\n` целиком; `\r\n`, разорванный между записями; срез внутри `\r\n`; суррогатная пара на стыке; короткий текст, который случайно встречается внутри старого. Проверка: `pnpm vitest run src/features/plugins/__tests__/outputDiff.test.ts` → зелёный.
- [x] 3.3 Там же тест на 200 псевдослучайных записях с фиксированным зерном: куски с `\n`, `\r\n`, `\r`, эмодзи; модель буфера хоста с пределом 1 МиБ UTF-8 и срезом по границе символа. Начальный текст взять почти у предела, чтобы срезы начались сразу. Проверка: та же команда → инвариант держится на каждом шаге.
- [x] 3.4 Подключить в `logEditor.tsx` по разделу 4: `shownRef`, сброс при создании редактора и в `clearLogs`. Проверка: `pnpm vitest run src/features/plugins/__tests__/logEditor.test.tsx` → 2.1–2.4 зелёные.

## 4. e2e

- [x] 4.1 Новый `e2e/pluginOutput.spec.ts`. События слать через `handleRuntimeEvent` из `/src/features/plugins/runtimeUi.tsx`, как `showMessage` в `e2e/pluginMessages.spec.ts`: сначала `{ type: "revealOutput", pluginId, channel, text }`, потом `outputChanged`. Точные поля взять из типа события. Сценарии: выделение двойным щелчком сохраняется после записи; вкладка в конце следует за выводом; отмотанная вверх остаётся на месте (сравнить `scrollTop`). Текст — 300 строк. Проверка: `pnpm e2e e2e/pluginOutput.spec.ts` → зелёный.
- [x] 4.2 Убедиться, что сценарий с выделением ловит ошибку: сохранить новый `logEditor.tsx` в `/tmp`, временно записать старый (`git show upstream/main:src/features/plugins/views/logEditor.tsx`), прогнать, вернуть новый. `git stash` не использовать: он общий на все worktree. Проверка: та же команда → на старом коде падает сценарий с выделением, после возврата всё зелёное. Вывод записать в журнал.

## 5. Проверки

- [x] 5.1 `pnpm vitest run src/features/plugins src/editor/core/cm` → зелёные.
- [x] 5.2 По одной: `pnpm typecheck`, `pnpm lint`, `pnpm format:check`, `pnpm knip` → без ошибок.
- [x] 5.3 `pnpm e2e e2e/pluginViews.spec.ts e2e/pluginMessages.spec.ts` → зелёные.

## 6. Материал для PR

- [x] 6.1 Запись выделения до и после: тот же сценарий e2e с `--trace on` или скриншоты по шагам, на старом и новом коде, Islands Light. Вид вкладки не меняется, поэтому вторая тема не нужна. Файлы в `/tmp/plugin-output-selection/`. Проверка: до — выделение пропало, после — осталось.

## 7. Завершение

- [x] 7.1 Сверить delta `specs/plugin-output-tabs/spec.md` с тем, что сделали. Проверка: `openspec validate review-feat-b-plugin-output-full-replace --strict` из основного дерева → valid.
- [x] 7.2 Локальный коммит `fix(plugins): keep the selection in an Output tab while the plugin writes`. Проверка: `git status --short` пуст, в `git log -1 --stat` только файлы из шапки.
- [x] 7.3 Записать в `agent-log.md` change'а вывод проверок и пути к материалам. На доску — `done`. Проверка: записи есть.
