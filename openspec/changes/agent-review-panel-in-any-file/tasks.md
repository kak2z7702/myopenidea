# Tasks

Код ревью есть только в `upstream/main`. Пути и тесты ниже — по `31adc6bac`. Issue, пуш и PR делает пользователь. Снимки и записи держим вне репозитория.

## 1. Решение и ветка

- [ ] 1.1 До кода получить решение мейнтейнера. Подготовить текст issue на английском в `pr-drafts/agent-review-panel-in-any-file-issue.md`: чего не хватает короткой панели, новый вид, переход в первый и последний файл, Keep All с вопросом и почему раньше её не ставили; попросить метку `needs-decision`. Пользователь публикует issue. Проверка: прочитать proposal.md → рядом с вопросом 1 записаны ответ и ссылка на issue. Без согласия к 1.2 не переходить; если решение другое, сначала поправить design и delta.
- [ ] 1.2 Завести worktree: `git worktree add --no-track -b feat/agent-review-panel-in-any-file .worktrees/agent-review-panel-in-any-file upstream/main`, в нём `pnpm install`. Основную копию не переключать. Проверка: `git -C .worktrees/agent-review-panel-in-any-file branch -vv` → ветка на `upstream/main`, upstream не задан.
- [ ] 1.3 Сверить код с design.md и узнать, влит ли `agent-review-stale-hunks`. Проверка: `git diff 31adc6bac HEAD -- src/features/agents/review e2e/agentInlineReview.spec.ts` → различия просмотрены, нужные поправки внесены в design.
- [ ] 1.4 Снять состояние до правки через скилл `verify`: файл вне очереди при трёх ждущих, ширина редактора 900, 600 и 320 px. Проверка: `pnpm dev:app`, `pnpm dev:status`, Tauri MCP → шесть снимков в Islands Light и Islands Dark, размер окна записан.

## 2. Переходы

- [ ] 2.1 В `navigation.test.ts` добавить тесты: из файла между ждущими «следующий файл» и «следующий кусок» ведут в первый, «предыдущий файл» в последний на первый кусок, «предыдущий кусок» в последний на последний кусок; после Keep File в среднем файле открывается следующий по пути. Проверка: `pnpm vitest run src/features/agents/review/navigation.test.ts` → падают тесты на переход в первый файл из середины, тест на Keep File проходит. Вывод сохранить для PR.
- [ ] 2.2 Изменить `adjacent` по решению 3 из design. Проверка: та же команда → проходят все тесты.

## 3. Подтверждение Keep All

- [ ] 3.1 Добавить вопрос в `keep.ts` и `actions.ts` по решению 4 и тексты в `en.json` и `zh.json`. Тесты: файл без кусков, нет редактора, отказ, согласие с ревизиями на момент вопроса, файл с кусками без вопроса. Проверка: `pnpm vitest run src/features/agents/review src/platform/locales/textCatalog.test.ts src/platform/i18n.test.ts` → проходят, при отказе `agentReviewKeep` не вызван.
- [ ] 3.2 Поправить e2e-тесты, которые запускают `agents.review.keepAll` из файла без кусков («the problem count of a file stays in sight under the bar» и сценарий `agent-review-stale-hunks`, если он влит): подтвердить вопрос. Проверка: `pnpm e2e e2e/agentInlineReview.spec.ts` → эти тесты проходят.

## 4. Панель

- [ ] 4.1 Собрать короткую панель в `panel.tsx` и `Panel.module.css` по решениям 1 и 2: стрелки, `N files`, Undo All, Keep All, меню ниже 480 px. Сохранить задержку `.late`. Обновить `panel.test.tsx`. Проверка: `pnpm vitest run src/features/agents/review/panel.test.tsx` → кнопки и порядок верные, `1 file` и `2 files`, файлы без кусков не считаются, при пустой очереди панели нет.
- [ ] 4.2 Добавить недостающие строки в `en.json` и `zh.json`, убрать неиспользуемые `… with agent changes` из `en`, `zh`, `it` и `ru`. Проверка: `pnpm vitest run src/platform/locales/textCatalog.test.ts src/platform/i18n.test.ts` → проходят.
- [ ] 4.3 После ответа на вопрос Keep All и Undo All вернуть фокус в редактор, если панель исчезла; после отказа оставить на кнопке. Проверка: e2e-тест с `document.activeElement` → после согласия фокус в `.cm-content`, после отказа на кнопке.
- [ ] 4.4 Обновить и дополнить `e2e/agentInlineReview.spec.ts`: первый и последний файл, второе нажатие в том же месте, Next Agent Change и пункт строки состояния из файла вне очереди открывают первый файл, отказ и согласие Keep All, вопрос при запуске `agents.review.keepAll` из вкладки чата, ширина 900, 600 и 320 px, русский и китайский интерфейс, панель не сдвигает текст. Проверка: `pnpm e2e e2e/agentInlineReview.spec.ts` → проходят в Chromium и WebKit, кнопки не выходят за край панели.
- [ ] 4.5 Переписать абзац о короткой панели в `docs/en/guide/agents.mdx` и `docs/zh/guide/agents.mdx`: стрелки, Undo All, Keep All с вопросом, чем отменить Undo All. Проверка: `grep -n "Next File\|下一个文件" docs/en/guide/agents.mdx docs/zh/guide/agents.mdx` → старого описания короткой панели нет, Next File with Agent Changes остался.

## 5. Проверка целиком и доказательства для PR

- [ ] 5.1 Повторить 1.4 с правкой при том же размере окна и снять вопрос Keep All. Проверка: `pnpm dev:app` через Tauri MCP → снимки после в Islands Light и Islands Dark при 900, 600 и 320 px, кнопки и текст читаются.
- [ ] 5.2 Пройти с клавиатуры: дойти до каждой кнопки, открыть меню при 320 px, отказаться от Keep All через Escape, согласиться, запустить Keep All из Find Action в чате. Проверка: Tauri MCP → запись или пронумерованные снимки, фокус виден на каждом шаге.
- [ ] 5.3 Проверить отмену Undo All: изменить строку в файле вне очереди, подтвердить Undo All, нажать Cmd+Z, затем Undo в уведомлении; отдельно нажать Cmd+Z в файле, который Undo All изменил. Проверка: приложение с настоящим агентом через Tauri MCP → поведение как в requirement «Отмена Undo»; если другое, исправить delta и design.
- [ ] 5.4 Прогнать проверки CI для фронтенда по одной. Проверка: `pnpm typecheck`, `pnpm lint`, `pnpm format:check`, `pnpm knip`, `pnpm test`, `pnpm build` → проходят. Rust и `src/bindings.ts` не менялись: `git diff --stat upstream/main` их не показывает.
- [ ] 5.5 Подготовить текст PR на английском в `pr-drafts/agent-review-panel-in-any-file.md` по `.github/pull_request_template.md` и скиллу `pr`: ссылка на issue с решением, вывод тестов до и после, места для снимков до и после в двух темах и в узком редакторе, запись работы с клавиатуры, известное поведение из «Risks». Проверка: прочитать файл → все доказательства получены на последнем коммите ветки.

## 6. Сверка перед архивированием

- [ ] 6.1 Убедиться, что `agent-review-queue-status` уже в архиве и «Короткая панель в файле без ждущих кусков» есть в основной спеке. Проверка: `grep -n "Короткая панель" openspec/specs/agent-inline-review/spec.md` → requirement найден.
- [ ] 6.2 Сверить delta с тем, что получилось, и убрать историю изменений из MODIFIED. Проверка: `openspec validate agent-review-panel-in-any-file --strict` → change валиден, scenarios совпадают с тестами и ручной проверкой.
