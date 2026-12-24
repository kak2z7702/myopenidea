# Задачи

Перед началом прочитайте `design.md`. Работа идёт в готовом worktree `/Users/alex/GolandProjects/myopenidea/.worktrees/rv-usage-previews`, ветка `fix/review-usage-previews`. Затронуты crate `ide-host` и фронтенд. Push, PR и archive делает координатор.

Тяжёлые команды (cargo, `pnpm build`, `pnpm gen:bindings`, `pnpm eval`, полный `pnpm test`) — только под `lock heavy-build` на доске `/Users/alex/GolandProjects/myopenidea/.agents-2026-12-22.md`. Сначала дождитесь, пока чужой lock снимут; строку `lock` пишите один раз, после работы — `unlock`. Замер запускать, когда на машине не идёт чужая сборка.

## 1. Рабочее дерево

- [x] 1.1 Записать `start` на доску. Проверка: `git branch --show-current` → `fix/review-usage-previews`, `git status --short` пуст.
- [x] 1.2 `git fetch upstream`, затем `git merge upstream/main`. Конфликт в `src/bindings.ts` или `commands.snap` решать перегенерацией, любой другой — остановиться и спросить. Проверка: `git merge-base --is-ancestor upstream/main HEAD` → код 0.
- [x] 1.3 `pnpm install`, затем под lock `pnpm gen:bindings`. Проверка: `git diff --stat` пуст или меняет только `src/bindings.ts` и `src-tauri/tests/commands.snap`; разницу закоммитить.

## 2. Замер: есть ли выигрыш

- [x] 2.1 Под lock: `cargo build --profile release-fast -p ide-host --bin openidea-server`. Проверка: есть `target/release-fast/openidea-server`.
- [x] 2.2 Временный `smoke/usageLines.measure.test.ts` по разделу «Сначала замер». Проверка: `OPENIDEA_SERVER=$PWD/target/release-fast/openidea-server pnpm smoke smoke/usageLines.measure.test.ts` → таблица по 20, 200, 1000 и 2000 файлам, строки в обоих вариантах совпали.
- [x] 2.3 Повторить прогон ещё раз. Записать обе таблицы, модель машины и оговорку про Node и stdio в `agent-log.md` change'а. Проверка: медианы двух прогонов на 1000 файлах отличаются не больше чем на 20%, иначе повторить на свободной машине.
- [x] 2.4 Сверить с критерием из `design.md`. Проверка: выполнен → дальше группа 3. Не выполнен → остановиться, убрать временный файл, записать итог, отдать решение координатору.

## 3. Тесты, которые падают до правки

- [x] 3.1 `src/features/code-insight/usageReads.test.ts`: частичный результат со строкой 1 файла `/p/A.java`; затем файл «открыт» (карта `open` в этом тесте); итоговый результат со строками 1 и 2 → текст есть у обоих мест и взят из редактора. Проверка: `pnpm vitest run src/features/code-insight/usageReads.test.ts` → падает, у строки 2 пустой текст.
- [x] 3.2 Там же: `fsReadFileLines` отвечает ошибкой, в ответе 3 файла → один вызов `fsReadTexts` со всеми тремя, `fsReadText` не вызван, превью на месте. Проверка: та же команда → падает.
- [x] 3.3 Там же: без частичных результатов `fetchUsages(context, 1)` читает строки с номером запроса `1`; с частичным результатом его чтение идёт с другим номером, а последнее — с `1`. Проверка: та же команда → падает.
- [x] 3.4 Там же: чтение частичного результата отклонено как отменённое → итоговый результат приходит, необработанных отказов промиса нет. Проверка: та же команда → падает.

## 4. Правка

- [x] 4.1 `src/editor/lsp/files.ts`, `readLinesAt`: параметр `request`; запасной путь и `local` через `readManyFileLines`. Проверка: `pnpm vitest run src/features/code-insight/usageReads.test.ts` → 3.2 зелёный.
- [x] 4.2 `src/features/code-insight/usages.ts`, `readLines`: порядок источников и общий `Promise.all` из дефекта 1. Проверка: та же команда → 3.1 зелёный.
- [x] 4.3 `fetchUsages`: свой `request` только в последнее чтение, `.catch` у частичного. Проверка: та же команда → весь файл зелёный.
- [x] 4.4 Rust-тест рядом с `fs_read_file_lines_returns_requested_lines_only`: запрос, отменённый до начала, возвращает ошибку отмены. Проверка: под lock `cargo nextest run -p ide-host fs_read_file_lines` → зелёные.

## 5. Проверки

- [x] 5.1 `pnpm vitest run src/features/code-insight src/features/analysis src/editor/lsp src/editor/navigation` → зелёные.
- [x] 5.2 По одной: `pnpm typecheck`, `pnpm lint`, `pnpm format:check`, `pnpm knip` → без ошибок.
- [x] 5.3 `pnpm e2e e2e/findUsages-ui.spec.ts e2e/usagePreviewLayout.spec.ts e2e/usagesPopupDemo.spec.ts e2e/usagesPopupLayout.spec.ts` → зелёные.
- [x] 5.4 Под lock, по одной: `cargo fmt --all --check`, `cargo clippy -p ide-host --all-targets -- -D warnings`, `cargo nextest run -p ide-host`. Проверка: без ошибок.
- [x] 5.5 Под lock: `pnpm gen:bindings`. Проверка: `git status --short` не показывает изменений в `src/bindings.ts`.

## 6. Материал для PR

- [x] 6.1 Повторить замер 2.2 на итоговом коде, сервер пересобрать под lock. Проверка: критерий по-прежнему выполнен, таблица в журнале.
- [x] 6.2 Результаты не изменились: под lock `OPENIDEA_SERVER=$PWD/target/release-fast/openidea-server pnpm eval --only java.petclinic.usages`. Проверка: расхождений с эталоном нет. Если стенд не запускается (нет JDK или jdtls), записать причину; доказательством остаётся тест «groups the same usages from whole-file lines and from only the needed lines» в `views.test.ts`. Итог: стенд не запустился (нет JDK и Maven), доказательством остался тест в `views.test.ts`.
- [x] 6.3 Удалить `smoke/usageLines.measure.test.ts`, его текст сохранить в `/tmp/usage-previews/` для описания PR. Проверка: `git status --short` его не показывает.

## 7. Завершение

- [x] 7.1 Локальный коммит `fix(usages): keep previews of files opened during a search`. Проверка: `git status --short` пуст; `git diff --stat upstream/main...HEAD` показывает только файлы исходного коммита ветки.
- [x] 7.2 Дополнить `agent-log.md`: цифры, вывод проверок, найденные новые вызовы `readManyFileLines`. На доску — `done`. Проверка: записи есть.
