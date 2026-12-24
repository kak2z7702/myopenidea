# Не звать `gh pr list` на каждый `vcsChanged` в заголовке сессии агента

Тип — производительность (лишние процессы и сетевые запросы). Находка статического ревью, severity medium. Отсутствие debounce видно по коду, частоту событий мы не измеряли.

## Проблема

1. Открыта сессия агента на feature-ветке. `SessionHeader` рисует `SessionAssets`, и эффект в `src/features/agents/SessionAssets.tsx:149-178` один раз загружает PR этой ветки через `commands.ghPrList(repoRoot, { search: "head:<branch>", limit: 5, ... })`.
2. Тот же эффект подписывается на `onIdeEvent("vcsChanged", ...)` и на каждое событие снова зовёт `loadBranchPrs()` (`SessionAssets.tsx:171-173`). Debounce нет, проверки «запрос уже идёт» нет, фильтра по `e.root` тоже нет: годится событие любого репозитория проекта.
3. Агент гоняет git: `git status` переписывает `.git/index`, дальше `git add`, `git commit`, `git fetch`. Бэкенд на каждое изменение метаданных `.git` эмитит `VcsChanged`, по одному на затронутый репозиторий (`crates/ide-host/src/project.rs:1008-1011`, `emit_vcs_changed` в `project.rs:4312-4322`).
4. На бэкенде `gh_pr_list` (`crates/ide-host/src/ops/github.rs:55-63`) запускает процесс `gh pr list`, а тот делает запрос к GitHub API. Навскидку это около секунды на вызов, не измеряли.
5. Здесь расходится: пачка `VcsChanged` от занятого агента превращается в пачку параллельных процессов `gh` и запросов к API. Они конкурируют с агентом за CPU и тратят лимит GitHub API, общий с остальными функциями IDE через `gh`. Несколько открытых заголовков сессий умножают это. Ответы ещё и приходят в произвольном порядке, и в `branchPrs` может остаться не самый свежий.

Для сравнения, стор VCS то же событие откладывает (`scheduleRepoRefresh(e.root, 200)`, `src/features/vcs/store.ts:971-973`).

Где именно проблема: обработчик `vcsChanged` в `SessionAssets` вызывает `gh pr list` сразу на каждое событие.

## Что меняем

- Откладываем перезагрузку PR примерно на 2 секунды после последнего `vcsChanged` и не запускаем новый вызов, пока идёт предыдущий (если за это время пришли события, делаем ещё один вызов после).
- Реагируем только на события своего репозитория (`e.root` совпадает с `repoRoot`).
- По возможности перезагружаем PR только когда сменились HEAD или ветка, плюс редкое периодическое обновление. Это решим при реализации, см. вопросы.

## Не меняется

- Что показывает заголовок: список PR ветки, формат, лимит 5.
- Команда `gh_pr_list` и её аргументы.
- Первая загрузка при открытии сессии или смене ветки остаётся немедленной.

## Вне объёма

- Общий кэш списка PR между вкладками на одной ветке и остановка запросов у скрытых вкладок.
- Периодический опрос GitHub: PR, закрытый или слитый на сайте, по-прежнему виден только после следующего события.
- Поведение при ошибке `gh`: список очищается, как сейчас.

## Критерий проверки

- vitest с фейковыми таймерами: эмитим 10 `vcsChanged` подряд и проверяем, что `ghPrList` вызван один раз после первой загрузки.
- vitest: событие с чужим `root` не вызывает `ghPrList`.
- Число процессов `gh` за прогон агента до и после можно посчитать вручную. Не измеряли.

## Открытые вопросы

- Достаточно ли debounce, или нужно сразу перейти на «только при смене HEAD»? Без периодического обновления PR, созданный агентом через `gh pr create`, появится в заголовке только при следующем изменении в `.git`. Предлагаем debounce плюс фильтр по `root`, а смену HEAD обсудить отдельно.
- Как часто на самом деле прилетает `VcsChanged` во время работы агента — не измеряли.

## Текст для GitHub issue

Title: Agent session header runs `gh pr list` on every `vcsChanged` event without debounce

**Summary**

`SessionAssets` reloads the branch's pull requests on every `vcsChanged` event, immediately, with no debounce, no in-flight guard and no repository filter. Each reload spawns `gh pr list`, a GitHub API round trip. A busy agent running git produces bursts of `vcsChanged`, so this starts overlapping `gh` processes and spends the GitHub API rate limit. Found by static review; event frequency not measured.

**Mechanism**

1. An agent session on a feature branch renders `SessionAssets`; the effect at `src/features/agents/SessionAssets.tsx:149-178` loads PRs via `commands.ghPrList(repoRoot, { search: "head:<branch>", ... })`.
2. The same effect subscribes to `vcsChanged` and calls `loadBranchPrs()` on every event (`SessionAssets.tsx:171-173`), regardless of `e.root`.
3. The agent runs `git status` / `add` / `commit` / `fetch`; each `.git` metadata change emits `VcsChanged`, one per affected repository (`crates/ide-host/src/project.rs:1008-1011`, `emit_vcs_changed` at `project.rs:4312-4322`).
4. `gh_pr_list` (`crates/ide-host/src/ops/github.rs:55-63`) spawns `gh pr list`, which calls the GitHub API.

The VCS store debounces the same event (`src/features/vcs/store.ts:971-973`); this handler does not. Responses can also arrive out of order, so `branchPrs` may end up with a stale result.

**Expected vs actual**

- Expected: at most one `gh pr list` per burst of git activity, only for the session's repository.
- Actual (by code reading): one `gh pr list` per `vcsChanged` event of any repository in the project, in parallel; multiplied by the number of open session headers.

**Proposed fix**

- Debounce the reload (~2 s) and skip starting a new call while one is in flight (run one trailing call if events arrived meanwhile).
- Ignore events whose `root` is not the session's `repoRoot`.
- Optionally: reload only when HEAD or the branch changes, plus a slow periodic refresh.

**How to verify**

- Vitest with fake timers: emit 10 `vcsChanged` events in a row, assert `ghPrList` is called once after the initial load; an event for another `root` causes no call.
- Counting `gh` processes during an agent run before/after: not measured.

## Решение

- Решение: берём с поправкой
- Приоритет: P2, сложность S
- Что поправить в proposal перед apply:
  - Предложенный фильтр по корню ошибочен: вне workspace `repoRoot === null` (`SessionAssets.tsx:115`), а сервер выбирает основной репозиторий. Строгое сравнение с `e.root` отключит обновления. Учесть также резервное событие с корнем проекта (`project.rs:4312–4322`).
  - Берём debounce, один выполняющийся запрос и одно отложенное обновление. Учесть перезапуск эффекта при изменении `busy`. Polling и ограничение только по HEAD не добавляем.
- Порядок и зависимости: прямых пересечений нет, можно параллельно с остальными.
- Не проверено: частота запуска процессов, расход API, заметность лагов.

## Сверка 2026-12-22

Сверяли с upstream/main 87f5a2882 чтением кода, ничего не запускали. Проблема на месте. Если этот раздел расходится с текстом выше, верен он.

- После #11891 эффект переехал: `src/features/agents/SessionAssets.tsx:280-309`, подписка на `vcsChanged` — строка 304. Репозиторий берётся из `taskRepoRoot`, прежнего `repoRoot` нет.
- Задержки, проверки «запрос уже идёт» и фильтра по корню по-прежнему нет. Компонент скрытой вкладки остаётся смонтированным и тоже подписан.
- Рядом такая же подписка перечитывает список корней (`SessionAssets.tsx:182-188`). Процесс `gh` она не запускает, трогать её не нужно.
- Собственные записи индекса IDE отсекает `vcs_path_changed` (`crates/ide-host/src/project.rs`). Остаются команды git самого агента и пользователя.
- Фильтр по корню: пропускаем событие, если `taskRepoRoot` известен, `e.root` — другой известный корень и не корень проекта. Резервное событие с корнем проекта (`project.rs:4851`) обязано обновлять список.
- При ошибке `gh` список очищается (`setBranchPrs([])`), поэтому сбой одного из параллельных вызовов убирает PR из заголовка.
