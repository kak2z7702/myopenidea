# Tasks

Реализацию вести в worktree от `main` с кодом ревью: на ветке спецификаций каталога `src/features/agents/review/` может не быть. Пути ниже — по `main` с этой фичей.

## 1. Виджет очереди

- [x] 1.1 Подготовить worktree от актуального `main` с кодом ревью. Проверить, что возвращает `activeEditor()`, когда открыта вкладка чата агента и очередь не пуста. Проверка: `pnpm tauri dev` и `pnpm dev:status` → зафиксировано, `null` редактор или скрытый последний текстовый файл; от этого зависит развилка в задаче 1.3.
- [x] 1.2 Добавить компонент пункта строки состояния в `src/features/agents/review/`: число файлов из `queueFiles()`, `null` при пустой очереди, кнопка вызывает `agents.review.nextChange`. Стили как у пункта Agents, иконка из `src/ui/icons.tsx`, например `diff`. Проверка: `pnpm vitest run src/features/agents/review` → при трёх файлах на кнопке 3, при пустой очереди кнопки нет, файл с `hunks: 0` в счётчик не входит.
- [x] 1.3 Зарегистрировать виджет `agents.review` в `src/features/agents/index.ts` рядом с `agents.status`: `align: "right"`, `title`, `priority` выше, чем у пунктов, которые можно раньше отдать переполнению. Если задача 1.1 показала скрытый редактор, нажатие при вкладке чата открывает файл очереди, а не продолжает обход скрытого файла. Проверка: `pnpm vitest run src/features/agents/review src/features/agents` → виджет появляется с очередью и исчезает без неё; сценарий вкладки чата открывает файл очереди.
- [x] 1.4 Добавить строки пункта, `aria-label` и подсказки в `src/platform/locales/text/en.json` и `zh.json`. Проверка: `pnpm vitest run src/platform/locales/textCatalog.test.ts src/platform/i18n.test.ts` → каталоги согласованы, неиспользуемых ключей нет.

- [x] 1.5 Короткая панель с Next File в файле без ждущих кусков: `panel.tsx`, состояние `elsewhere` в `reviewField`, удержание текста в `holdingCaretLine`. Проверка: `pnpm vitest run src/features/agents/review` → кнопка одна, число файлов верное, панель есть с первого кадра, при пустой очереди её нет.
- [x] 1.6 Счётчик проблем стоит под верхними панелями: `src/editor/core/cm/cornerInset.ts`. Проверка: `pnpm e2e e2e/agentInlineReview.spec.ts e2e/cornerInset.spec.ts` → счётчик виден и нажимается под панелью.

## 2. Сценарии в интерфейсе и документация

- [x] 2.1 Расширить `e2e/agentInlineReview.spec.ts`: файл B без кусков при очереди в файле A; счётчик 3 → 2 → нет пункта; вкладка чата; выключенная настройка с оставшимся куском; пустая очередь без пункта. Проверка: `pnpm e2e e2e/agentInlineReview.spec.ts` → сценарии спеки про пункт строки состояния проходят.
- [x] 2.2 Описать пункт в разделе про ревью в `docs/en/guide/agents.mdx` и `docs/zh/guide/agents.mdx`: где виден, что считает, что делает нажатие, что очередь открывается через Next Agent Change, если строка состояния или виджет скрыты. Проверка: `grep -n "status bar\|строк" docs/en/guide/agents.mdx docs/zh/guide/agents.mdx` → в обоих руководствах пункт назван рядом с ревью.

## 3. Проверка в приложении

- [ ] 3.1 Проверить в запущенном приложении сценарии из proposal «Критерий проверки»: другой файл, три файла, чат, выключенная настройка, узкое окно, compact mode. Проверка: `pnpm tauri dev` и `pnpm dev:status` → снимки Islands Light и Islands Dark, фокус кнопки виден, на узком окне пункт на строке или в меню переполнения и открывает очередь. Снимки в репозиторий не класть.
- [ ] 3.2 Прогнать клиентские проверки затронутого фронтенда. Бэкенд не менялся. Проверка: `pnpm typecheck`, `pnpm lint`, `pnpm format:check`, `pnpm knip`, `pnpm vitest run src/features/agents/review src/platform/locales/textCatalog.test.ts src/platform/i18n.test.ts`, `pnpm e2e e2e/agentInlineReview.spec.ts` → проверки проходят.

Сделано 30.12.2026 на ветке `feat/agent-review-queue-status` (9ac85c77, от `main` 3125c5a3). 3.1 проверена только в браузере, снимки в обеих темах, узкое окно и compact mode; запущенного приложения не было, поэтому пункт открыт. В 3.2 прошло всё, `e2e` только в Chromium: WebKit в облаке нет.

## 4. Сверка перед архивированием

- [ ] 4.1 Сверить добавленное требование и MODIFIED «Выключенное ревью ничего не делает» с итогом реализации, убрать историю изменений из MODIFIED. Проверка: `openspec validate agent-review-queue-status --strict` → изменение валидно, в дельте только итоговое поведение.
