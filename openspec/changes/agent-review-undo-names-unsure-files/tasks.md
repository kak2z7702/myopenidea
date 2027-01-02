## 1. Бэкенд (`ide-agent`)

- [x] 1.1 Пометка `unconfirmed` у любого файла, который агент не назвал (решения 1 и 2). Проверка: `agent_review_unconfirmed_marks_files_no_edit_names`.
- [x] 1.2 Пометка возвращается вместе с файлом, когда Undo отменили (решение 3). Проверка: `a_change_no_edit_names_is_marked_as_of_an_unknown_author`.

## 2. Окно

- [x] 2.1 Отдельный список в подтверждении Undo All, тексты на английском, китайском и русском. Проверка: `undo.test.ts`.
- [x] 2.2 Руководство, `docs/en/guide/agents.mdx` и `docs/zh/guide/agents.mdx`.

## 3. Проверки перед PR

- [x] 3.1 Тесты `ide-agent`, тесты ревью в `ide-host`, vitest, clippy, fmt, typecheck, lint.
- [x] 3.2 Окно в приложении, Islands Light и Islands Dark, снимки до и после. Linux, агент поддельный.
