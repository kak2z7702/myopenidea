# Tasks

Работаем в отдельном worktree от свежего `upstream/main`, ветку заводим с `--no-track`. Папку `openspec` в ветку PR не добавляем: в `upstream/main` её нет. Номера строк в design.md сверяем заново.

## 1. Тесты, которые падают до фикса

Тесты пишем в `crates/ide-agent/src/tests.rs` на `Checkout` и `one_turn`, для LF и CRLF. Имена начинаем с `whole_task_`.

- [x] 1.1 Неотслеживаемый файл из 216 строк, агент заменил одну: `changes` даёт `Modified`, 1, 1, `base_text` возвращает текст на старте и отличается от файла одной строкой. Проверка: `cargo nextest run -p ide-agent -E 'test(whole_task_untracked_edit)'`, до фикса падает на `Added` и 216.
- [x] 1.2 Отслеживаемый файл с правками пользователя до задачи, агент заменил другую строку: 1, 1, правки пользователя есть в `base_text`. Проверка: `cargo nextest run -p ide-agent -E 'test(whole_task_dirty_edit)'`, до фикса падает на числах.
- [x] 1.3 Агент удалил неотслеживаемый файл: в списке `Deleted`, откат возвращает текст на старте, после отката список пуст. Проверка: `cargo nextest run -p ide-agent -E 'test(whole_task_untracked_deleted)'`, до фикса падает, потому что файла в списке нет.
- [x] 1.4 Агент вернул отслеживаемый файл с правками пользователя к `HEAD`: файл в списке, откат возвращает правки. Проверка: `cargo nextest run -p ide-agent -E 'test(whole_task_dirty_reverted)'`, до фикса падает, потому что файла в списке нет.
- [x] 1.5 Агент поменял файл и вернул как было: списка нет. Проверка: `cargo nextest run -p ide-agent -E 'test(whole_task_back_to_start)'`, до фикса падает, потому что файл остаётся в списке.
- [x] 1.6 Записать вывод падающих тестов для описания PR. Проверка: `cargo nextest run -p ide-agent -E 'test(whole_task_)'`, падают все пять, вывод сохранён вне репозитория.

## 2. База для списка и diff (ide-agent)

- [x] 2.1 Завести `at_task_start` и перевести на неё `restore_content`. Проверка: `cargo nextest run -p ide-agent -E 'test(roll) or test(restore)'`, существующие тесты отката проходят без правок ожиданий.
- [x] 2.2 `TaskBase::changes` пересчитывает файлы из `before` через `compare_turn`, удалённый файл без копии показывает как `Deleted`. Проверка: `cargo nextest run -p ide-agent -E 'test(whole_task_back_to_start) or test(last_turn)'`, проходят.
- [x] 2.3 `base_text` для `SinceStart` берёт копию, без копии отвечает ошибкой, `Group` читает `HEAD`. Проверка: `cargo nextest run -p ide-agent -E 'test(whole_task_untracked_edit) or test(whole_task_dirty_edit) or test(the_group_view)'`, проходят.
- [x] 2.4 `git mv` файла из `before`: одна строка, числа и левая сторона от копии старого пути, откат возвращает старый файл. Проверка: `cargo nextest run -p ide-agent -E 'test(whole_task_renamed) or test(rolling_back_a_rename)'`, проходят.
- [x] 2.5 `grouped_changes` для задачи в checkout отдаёт тот же список, что `changes`. Проверка: `cargo nextest run -p ide-agent -E 'test(whole_task_grouped_local)'`, числа 1 и 1; `cargo nextest run -p ide-host -E 'test(automation)'`, проходит.

## 3. Файлы, которых Git не показал (ide-agent)

- [x] 3.1 Добавить в список файлы из `before` по правилам решения 3 в design.md. Проверка: `cargo nextest run -p ide-agent -E 'test(whole_task_untracked_deleted) or test(whole_task_dirty_reverted)'`, проходят.
- [x] 3.2 Коммит посреди задачи: закоммиченного файла в списке нет, после новой правки `base_text` и откат дают одно содержимое. Проверка: `cargo nextest run -p ide-agent -E 'test(whole_task_committed) or test(commits_made_during)'`, проходят.
- [x] 3.3 Удалённая неотслеживаемая `node_modules` строк не добавляет. Проверка: `cargo nextest run -p ide-agent -E 'test(whole_task_regenerated)'`, проходит.
- [x] 3.4 Вложенный репозиторий: правка неотслеживаемого файла даёт 1 и 1, удалённый виден и откатывается. Проверка: `cargo nextest run -p ide-agent -E 'test(whole_task_nested)'`, проходит.
- [x] 3.5 Копии нет: файл больше 8 МиБ и задача с удалённой папкой копий. В списке без чисел, `base_text` отвечает ошибкой, откат отказывает и файлы не меняет. Проверка: `cargo nextest run -p ide-agent -E 'test(whole_task_without_copy)'`, проходит.
- [x] 3.6 Посчитать строки кода без тестов. Проверка: `git diff --stat upstream/main`, если больше 250, остановиться и предложить пользователю разбивку из design.md.

## 4. Объяснение вместо diff (фронтенд)

- [x] 4.1 `readDiffSide` пробрасывает ошибку для `agentBase`, Last Turn передаёт её через поле `error`, строка добавлена в `en.json` и `zh.json`. Тесты рядом с «the diff of an agent change» в `unread.test.tsx`. Проверка: `pnpm vitest run src/features/agents/unread.test.tsx src/platform/locales/textCatalog.test.ts src/platform/i18n.test.ts`, при ошибке сторона не пустая, а с объяснением; до правки новый тест падает.
- [x] 4.2 Отдельное окно diff: файл цепочки с ошибкой пропущен, для открываемого файла показано уведомление. Проверка: `pnpm vitest run src/features/vcs/__tests__/diffWindow.test.ts`, проходит.

## 5. Проверки перед PR

- [x] 5.1 Поправить описания `AgentChange` и `AgentChangesView`, обновить привязки. Проверка: `pnpm gen:bindings && git diff src/bindings.ts`, изменились только комментарии.
- [x] 5.2 Rust целиком: в CI на Ubuntu после слияния (PR 14332 поверх этого). Проверка: `cargo fmt --all --check`, `cargo clippy --workspace --all-targets -- -D warnings`, `cargo nextest run -p ide-agent`, `cargo nextest run --workspace`, всё проходит.
- [x] 5.3 Фронтенд: локально и в CI; e2e прошли в CI на PR 14332. Проверка: `pnpm typecheck`, `pnpm lint`, `pnpm format:check`, `pnpm knip`, `pnpm test`, `pnpm build`, `pnpm e2e e2e/agentFocusInput.spec.ts e2e/agentParallelComparison.spec.ts e2e/agentStatusFit.spec.ts`, всё проходит.
- [x] 5.4 Замерить чтение списка на 1000 неотслеживаемых файлов по 10 КиБ, агент поменял 200. Проверка: временный тест с таймером до и после на одной машине, числа записаны для PR, в ветке теста нет. Если стало больше чем вдвое медленнее, остановиться и спросить.
- [x] 5.5 Проверить в приложении навыком `verify`: сценарий со скрина, файл с правками до задачи, удалённый неотслеживаемый файл с откатом, файл больше 8 МиБ. Проверка: сводка, вкладка Changes и diff показывают +1 −1, удалённый файл вернулся, вместо diff большого файла объяснение.

## 6. Документация, доказательства и сверка

- [x] 6.1 В `docs/en/guide/agents.mdx` и `docs/zh/guide/agents.mdx`, в абзаце про Show changes, распространить фразу о правках пользователя до задачи на Git и дописать случай без начальной версии. Проверка: `git diff --stat docs`, изменены оба файла, смысл одинаковый; `pnpm format:check` проходит.
- [x] 6.2 Собрать доказательства по таблице из `AGENTS.md`. Bug fix: вывод тестов из 1.6 и после фикса. Visible UI: скриншоты до и после в одном состоянии и размере окна, Islands Light и Islands Dark, объяснение ещё и в узком окне. Backend / IPC: вывод тестов и слова, что типы не изменились. Settings / persisted data: задача, созданная прошлой версией, открывается, список и откат работают. Performance: числа из 5.4. Проверка: каждая строка таблицы закрыта файлом или выводом с последнего коммита ветки, скриншоты в репозиторий не попали.
- [x] 6.3 Подготовить описание PR навыком `pr` и отдать пользователю, публикует он сам. Проверка: `git diff --name-only upstream/main`, в списке нет `openspec/`.
- [x] 6.4 Сверить delta `agent-task-changes` с тем, что вышло в работе, убрать из неё историю, решения из журнала перенести в design.md. Проверка: `openspec validate agent-changes-uncommitted-base --strict`, change валиден, у каждого scenario есть тест или шаг из 5.5.
