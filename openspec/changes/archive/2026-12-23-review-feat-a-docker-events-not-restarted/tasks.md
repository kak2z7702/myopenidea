# Задачи

Сначала прочитайте `design.md` и `specs/services-docker-events/spec.md` этой папки. Папка `openspec/` лежит в основном дереве `/Users/alex/GolandProjects/myopenidea`, в worktree её нет. Код правим только в worktree. Меняются два файла: `src/features/services/store.ts` и `src/features/services/connectionState.test.ts`. Rust и типы не меняются, `gen:bindings` не нужен. Коммит делаете вы; push, PR и archive — координатор.

Доска — `/Users/alex/GolandProjects/myopenidea/.agents-$(date +%F).md`, писать только через `>>`. Тяжёлые прогоны — когда `heavy-build` свободен: дописать `lock`, после прогона `unlock`. Вывод тестов до и после складывайте в `agent-log.md` этой папки, он пойдёт в PR.

## 1. Рабочее дерево

- [x] 1.1 Из основного дерева: `git fetch upstream`, затем `git worktree add --no-track -b fix/docker-events-restart .worktrees/docker-events-restart upstream/main`. Проверка: `git -C .worktrees/docker-events-restart branch --show-current` → `fix/docker-events-restart`.
- [x] 1.2 Строка `start` на доску: ветка и два файла. Проверка: `tail -1` доски → ваша строка.
- [x] 1.3 `pnpm install` в worktree. Проверка: `pnpm vitest run src/features/services` → зелёные до правок.
- [x] 1.4 Посмотреть, не влит ли PR #12273 и не меняет ли он теперь `store.ts`. Проверка: `gh pr view 12273 --repo l0ng-ai/openidea --json state,files` → `store.ts` в списке нет. Если есть, остановиться и сообщить координатору.

## 2. Тесты до правки

Все — в `connectionState.test.ts`, новый блок `describe("Docker events stream")`. Моки `backend.*`, `ready` и `ok` уже есть. Тесты с опросом — на `vi.useFakeTimers()`, включённых до `watch()`; в `finally` вызвать `stop()` и `vi.useRealTimers()`, как в первом тесте файла. «Поток закончился» — `backend.events.mockResolvedValueOnce(ok(null))`, дальше срабатывает обычный мок с вечным обещанием.

- [x] 2.1 Дерево закрыли и открыли: `watch()`, дождаться одного вызова `backend.events`, отписаться, снова `watch()`. Ждём второй вызов без ожидания опроса. Проверка: `pnpm vitest run src/features/services/connectionState.test.ts` → падает.
- [x] 2.2 Поток закончился сам, снимок ready. Через 1 с вызов один, через 10 с — два. Проверка: та же команда → падает на втором ожидании.
- [x] 2.3 Подключение изменили: `watch()`, один вызов, `saveConnection` с другим `endpoint`. Ждём второй вызов с новым `endpoint` во втором аргументе. Проверка: та же команда → падает.
- [x] 2.4 Поток закончился сам, до опроса отписались и снова `watch()`. Ждём второй вызов сразу. Проверка: та же команда → падает.
- [x] 2.5 Поток не открывается: `backend.events` всегда отклоняется. За 60 с ждём ровно 7 вызовов: первый и по одному на опрос. Проверка: та же команда → падает, сейчас вызов один.
- [x] 2.6 Охранный: поток закончился, затем `disconnectConnection("box")`, прошло 20 с. Вызов остался один. В конце вернуть подключение или сбросить `conns`, чтобы не задеть соседние тесты. Проверка: та же команда → зелёный до и после.

Вывод падающих тестов сохранить в `agent-log.md`.

## 3. Правка

- [x] 3.1 `store.ts`: `ended` и пять мест из раздела «Решения» (`refresh`, `finally` в `startEvents`, опрос в `watch`, `stopEvents`, `resetForHostChange`). Комментарий над `watch()` поправить, только если он перестал быть верным. Проверка: `pnpm vitest run src/features/services` → все зелёные, существующие тесты не менялись.
- [x] 3.2 Доказать, что тест на частоту ловит цикл: временно убрать условие с `ended` из `refresh`. Проверка: та же команда → 2.5 падает; вернуть условие → зелёный.
- [x] 3.3 Просмотреть diff. Проверка: `git diff --stat` → только два файла.

## 4. Проверки и коммит

- [x] 4.1 Проверка: `pnpm typecheck`, `pnpm lint`, `pnpm format:check`, `pnpm knip`, каждая отдельно → без ошибок.
- [x] 4.2 Под lock. Проверка: `CI=1 pnpm e2e e2e/services.spec.ts` → зелёные. Упавший тест повторить на чистом `upstream/main` и записать результат.
- [x] 4.3 Под lock. Проверка: `pnpm test`, затем `pnpm build` → зелёные. Чужой упавший тест повторить отдельно и записать результат.
- [x] 4.4 Сверить `specs/services-docker-events/spec.md` с тем, что вышло. Расхождения записать в `agent-log.md`, спеку без координатора не менять. Проверка: из основного дерева `openspec validate review-feat-a-docker-events-not-restarted --strict` → valid.
- [x] 4.5 Перед коммитом `git branch --show-current`, затем коммит `fix(services): reopen the Docker events stream after it stops`. Проверка: `git show --stat HEAD` → два файла; `git status --short` → пусто.
- [x] 4.6 Строка `done` на доску, lock снят. В отчёте: хэш коммита, diff по файлам, вывод тестов до и после, отклонения. Проверка: `tail -1` доски → ваша строка.
