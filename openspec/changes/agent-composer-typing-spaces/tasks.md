# Задачи

Код приложения на этом шаге не меняем, пока proposal не принят. Коммит только по просьбе пользователя.

Перед apply сверить номера строк из `design.md` с деревом.

## 1. Падающие тесты

- [x] 1.1 Добавить `e2e/agentComposerTyping.spec.ts`: в поле агента с текстом у края ряда набрать 120 пробелов. Черновик содержит их все, поле стало выше, каретка не выходит за правый край. Имя файла добавить в `testMatch` проекта `webkit` в `playwright.config.ts`. Проверка: `pnpm e2e --project=webkit e2e/agentComposerTyping.spec.ts` → до правки тест падает: каретка за краем, высота прежняя.
- [x] 1.2 Добавить `src/features/agents/composerInputLog.test.ts`: пока запись выключена, событий нет; в записи есть виды событий, `repeat`, `inputType`, `fromStore`, длины и размеры поля; набранной фразы и её символов в ней нет; хранится не больше 5000 событий; после выключения они уходят в лог один раз. Проверка: `pnpm vitest run src/features/agents/composerInputLog.test.ts` → до реализации падает.

## 2. Пробелы у края ряда

- [x] 2.1 В `Composer.module.css` убрать `white-space: pre-wrap` у `.field .cm-content`. Проверка: `pnpm e2e --project=webkit e2e/agentComposerTyping.spec.ts`, `pnpm vitest run src/features/agents/composerRedesign.test.tsx` → проходят.
- [x] 2.2 Сравнить поле в приложении до и после: длинный русский текст, чипы, плейсхолдер, пробелы у края. Если чипы или плейсхолдер поехали, вернуть `pre-wrap` только им. Проверка: `pnpm dev:app`, снимки в Islands Light и Islands Dark, обычная и узкая панель → длинный текст, чипы и плейсхолдер как до правки, пробелы переходят на новый ряд, каретка в поле.

## 3. Запись событий

- [x] 3.1 Добавить модуль `src/features/agents/composerInputLog.ts` и подключить его к полю в `Composer.tsx` по решениям 3–5 из `design.md`. Проверка: `pnpm vitest run src/features/agents/composerInputLog.test.ts` → проходит.
- [x] 3.2 Зарегистрировать действие `agents.recordComposerInput` с `toggled`, индикатор в строке состояния и уведомления при включении и выключении. Все строки добавить в `en.json` и `zh.json`. Проверка: `pnpm vitest run src/platform/locales/textCatalog.test.ts src/platform/i18n.test.ts src/features/agents/composerInputLog.test.ts` → проходят.

## 4. Проверка в приложении

- [ ] 4.1 При масштабе 110 % включить запись через Search Everywhere, набрать 10 строк через Shift+Enter, подержать пробел, нажать стрелку вверх, удалить пробелы, набрать двойной пробел, попробовать диктовку, выключить запись. Повторить набор, пока агент отвечает. Проверка: `pnpm dev:app` → индикатор появился и пропал, в логе есть события каждого шага, набранного текста нет; в журнале apply записано, чем отличаются удержание пробела, двойной пробел и диктовка. Если симптом повторился, приложить запись, источник здесь не править.
- [x] 4.2 Проверить, что запись не мешает: перезапустить приложение с включённой записью и сравнить быстрый набор с записью и без неё. Проверка: `pnpm dev:app` → после перезапуска запись выключена, индикатора нет, задержки при наборе на глаз не видно.
- [ ] 4.3 Посмотреть индикатор и уведомления в Islands Light и Islands Dark, в узком окне, с китайским интерфейсом и с клавиатуры. Проверка: снимки в приложении → строка состояния не ломается, индикатор получает фокус и выключает запись по Enter.
- [x] 4.4 Прогнать проверки фронтенда. Проверка: `pnpm typecheck`, `pnpm lint`, `pnpm format:check`, `pnpm knip`, `pnpm test`, `pnpm build`, `pnpm e2e e2e/agentComposerTyping.spec.ts` → без ошибок.

## 5. Сверка deltas

- [ ] 5.1 Сверить `specs/agent-composer-input/spec.md`, `proposal.md` и `design.md` с итогами apply: сценарии совпадают с поведением, непроверенное названо, истории правок в спеке нет. Проверка: `openspec validate agent-composer-typing-spaces --strict` → valid.
