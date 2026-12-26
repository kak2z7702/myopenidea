# Tasks

Код пишем в worktree `.worktrees/subagent-chip-focus`, ветка `fix/subagent-chip-focus` от свежего `upstream/main`. Все команды запускаем оттуда. Долгие проверки гоняем по одной, перед ними смотрим `lock heavy-build` на доске агентов. Rust, `src/bindings.ts` и тексты не трогаем.

## 1. Регрессионные тесты

- [x] 1.1 Создать worktree: `git worktree add --no-track -b fix/subagent-chip-focus .worktrees/subagent-chip-focus upstream/main`, затем `pnpm install`. Если ветка уже есть, взять её. Проверка: `git branch --show-current` и `git diff --stat af9575e9b HEAD -- src/features/agents/session src/features/agents/SessionEditor.tsx src/ui/Popup.tsx src/workbench/focus.ts` → ветка `fix/subagent-chip-focus`; если файлы изменились, сначала сверить с ними `design.md`.
- [x] 1.2 Дописать `src/features/agents/session/workingSubagents.test.tsx`. Обёртка с классом `composerArea` и `[data-agent-composer] .cm-content`, задача в store. Падают до правки: фокус в окне, на кнопке сведений, на кнопке с описанием; закончил один из двух, фокус был у него. Проходят до правки: фокус на фишке другого субагента, в поле ввода, в постороннем элементе, в `body` при закрытом окне; задача в архиве; поля ввода нет; область ввода размонтирована вместе с фишкой. Проверка: `pnpm vitest run src/features/agents/session/workingSubagents.test.tsx` → падают только перечисленные первыми, вывод сохранить для PR.
- [x] 1.3 Написать `e2e/agentSubagentChipFocus.spec.ts` и добавить его в `testMatch` проекта `webkit` в `playwright.config.ts`: без этого он пойдёт только в Chromium. Завершение субагента имитировать через store, после него печатать текст и смотреть, где он оказался. Падают до правки: боковая панель с открытым `README.md`, фокус в окне и на кнопке; вкладка редактора, фокус на кнопке. Проходят до правки: вкладка редактора, фокус в окне; фокус в файле; фокус в поле ввода с курсором в середине черновика; Enter на описании открывает переписку, и набранный текст не попадает в файл. Проверка: `pnpm e2e e2e/agentSubagentChipFocus.spec.ts` → в WebKit и Chromium падают только перечисленные первыми, вывод сохранить для PR.
- [x] 1.4 Туда же добавить сенсорный экран (`hasTouch`, `isMobile`, размер планшета 1180×820): боковая панель с файлом, фокус в окне. После завершения `activeElement` внутри сессии, это не текстовое поле, файл фокус не получил. Проверка: та же команда → до правки тест падает, потому что фокус уходит в файл.
- [x] 1.5 Снять состояние «до» для PR: пронумерованные кадры или короткая запись, боковая панель и файл, окно фишки открыто, субагент закончил, набран текст. Проверка: просмотреть кадры → текст виден в файле. Кадры в репо не добавлять.

## 2. Правка

- [x] 2.1 В `src/features/agents/session/toolEntries.tsx` добавить передачу фокуса из `SubagentChip` по `design.md`: ref на фишку и содержимое окна, layout-cleanup, микрозадача, ветка для сенсорного экрана. Передать `taskId` из `ActivityBar` в `SessionComposer.tsx`, обновить вызовы в существующих тестах. Проверка: `pnpm vitest run src/features/agents/session/workingSubagents.test.tsx` → все тесты проходят.
- [x] 2.2 Проверить сценарии в браузере. Проверка: `pnpm e2e e2e/agentSubagentChipFocus.spec.ts` → все проходят в WebKit и Chromium. Затем `pnpm e2e e2e/agentSubagentChipFocus.spec.ts --repeat-each=10` → ни одного падения, порядок с таймером устойчив.
- [x] 2.3 Проверить границы правки. Проверка: `git status --short` → изменены только `toolEntries.tsx`, `SessionComposer.tsx`, `workingSubagents.test.tsx`, `playwright.config.ts` и новый e2e; `Popup.tsx`, `focus.ts` и `locales` не тронуты.

## 3. Проверки фронтенда

- [x] 3.1 Проверка: `pnpm typecheck` → без ошибок.
- [x] 3.2 Проверка: `pnpm lint` → без новых замечаний.
- [x] 3.3 Проверка: `pnpm format:check` → без замечаний.
- [x] 3.4 Проверка: `pnpm knip` → без новых замечаний.
- [x] 3.5 Проверка: `pnpm test` → весь vitest проходит; файлы с падениями по нагрузке машины проходят при повторном запуске.
- [x] 3.6 Проверка: `pnpm build` → сборка успешна.
- [x] 3.7 Проверка: `pnpm e2e e2e/agent e2e/mobileAgentTasks.spec.ts e2e/dialogFocus.spec.ts` → проходят. Упавшие по нагрузке повторить с меньшим числом воркеров (`--last-failed --workers=2`); остальные упавшие не из-за нас повторить на чистом `upstream/main` и записать результат.

## 4. Приложение и доказательства

- [x] 4.1 Проверить в приложении: `pnpm dev:app`, Tauri MCP по порту из `pnpm dev:status`. Боковая панель с файлом, фокус в окне и на кнопке, завершение субагента через store или настоящим субагентом. Проверка: `document.activeElement` и набранный текст → поле ввода сессии, файл не изменился. Записать, каким способом завершали.
- [x] 4.2 Повторить 4.1 с неактивным окном IDE: фокус на кнопке, переключиться в другое приложение, субагент закончил, вернуться. Проверка: набрать текст → он в поле ввода.
- 4.3 Не проверяем по решению пользователя: экранную клавиатуру на настоящем телефоне или планшете. Проверен только эмулируемый сенсорный экран в Playwright; об этом пишем в PR.
- [x] 4.4 Снять кадры или запись «после» на финальной версии ветки, в том же состоянии и размере окна, что в 1.5. Проверка: просмотреть кадры → текст в поле ввода, файл не изменился.

## 5. Сверка delta и описание PR

- [x] 5.1 Сверить delta с тем, что выяснилось в группах 2–4, особенно требование о сенсорном экране. Проверка: `openspec validate subagent-chip-focus-on-finish --strict` из основного дерева → `is valid`.
- [x] 5.2 Подготовить заголовок и описание PR на английском по `.github/pull_request_template.md` и отдать текстом. Заголовок вида `fix(agents): keep focus in the session when a subagent chip goes away`. Без `Closes`: issue нет. Указать тесты, которые падают на main и проходят в ветке, строки результатов из группы 3, место для кадров «до» и «после», что ещё могло затронуть, что не проверяли. Проверка: сверить с разделом «Issues & PRs» в `CLAUDE.md` → есть доказательства для строк Bug fix и Interaction.
- [x] 5.3 После просьбы пользователя закоммитить и передать ему ветку. Проверка: `git branch --show-current` и `git branch -vv` → ветка `fix/subagent-chip-focus` без чужого upstream. Назвать команду первого пуша. Пушит и создаёт PR пользователь.

## 6. Кнопка и окно в спеке

- [x] 6.1 Описать в delta кнопку с моделью и временем и окно «Subagent Info» по коду upstream/main. Проверка: сверить каждое утверждение с `toolEntries.tsx`, `model.ts`, `translate.rs`, `timeline.rs` и тестами; `openspec validate subagent-chip-focus-on-finish --strict` → `is valid`.
