# Дизайн: список PR в заголовке сессии

Исполнителю: здесь всё, что нужно для правки. В `proposal.md` разделы «Решение» и «Сверка 2026-12-22» — фон, при расхождении верен этот файл.

## Как сейчас

`src/features/agents/SessionAssets.tsx`, эффект под комментарием «Discover PRs opened from the session's current feature branch». Строки ниже — по upstream/main 87f5a2882, ищите по именам.

1. Эффект запускается при смене `canQueryTaskRepo`, `taskRepoRoot`, `activeBranch`, `busy` и сразу зовёт `loadBranchPrs()`, то есть `commands.ghPrList`. На бэкенде это процесс `gh pr list` и запрос к GitHub.
2. Он же подписан на `onIdeEvent("vcsChanged", loadBranchPrs)`: каждое событие — ещё один процесс.
3. Проблема здесь: пачка событий даёт пачку параллельных процессов, а ответы приходят в любом порядке.

## Что на самом деле меняет список PR

| событие                                                  | что видит IDE                                             | что обновляет список                                                |
| -------------------------------------------------------- | --------------------------------------------------------- | ------------------------------------------------------------------- |
| checkout                                                 | `vcsChanged`, потом другой `head` и другой `activeBranch` | перезапуск эффекта, загрузка сразу                                  |
| push                                                     | меняется `refs/remotes/**`, приходит `vcsChanged`         | отложенная загрузка                                                 |
| агент выполнил `gh pr create` для уже отправленной ветки | в `.git` может не измениться ничего                       | конец хода: `busy` меняется, эффект перезапускается, загрузка сразу |
| PR слили или закрыли на сайте                            | ничего                                                    | следующее событие любого вида                                       |

Отсюда два требования: `busy` остаётся в зависимостях эффекта, а загрузка при запуске эффекта не откладывается.

## Решение

### 1. Планировщик в отдельном файле

Новый `src/features/agents/branchPrRefresh.ts` без React:

```ts
/** Quiet time after the last repository change before the list is read again. */
export const BRANCH_PR_QUIET_MS = 2_000;
/** A repository that keeps changing is still read this often. */
export const BRANCH_PR_MAX_WAIT_MS = 10_000;

export function branchPrRefresh(load: () => Promise<void>): {
  /** Reads at once (first load). */
  now(): void;
  /** Reads once the repository has been quiet; joins a pending or running read. */
  schedule(): void;
  dispose(): void;
};
```

Состояние: `running`, `timer`, `changedAt: number | null` (время первого события, которое ещё не прочитано), `disposed`.

- `schedule()`: `changedAt ??= Date.now()`. Если `running`, больше ничего не делаем. Иначе переставляем таймер.
- Задержка таймера: `Math.max(0, Math.min(BRANCH_PR_QUIET_MS, changedAt + BRANCH_PR_MAX_WAIT_MS - Date.now()))`.
- Запуск чтения: снять таймер, `changedAt = null`, `running = true`, вызвать `load()`.
- Чтение закончилось, успешно или с ошибкой: `running = false`. Если `disposed` — выйти. Если `changedAt !== null`, поставить таймер по той же формуле. Сколько бы событий ни пришло во время запроса, повтор один.
- `dispose()`: `disposed = true`, снять таймер. После него ни `now`, ни `schedule` ничего не запускают.
- `load` не должен ронять планировщик: завершение ловим через `.then(done, done)`.

Потолок ожидания нужен потому, что занятый агент меняет `.git` чаще раза в 2 секунды, и обычный debounce не сработал бы до конца хода.

`debounce` из `src/editor/lsp/lsp.ts` не подходит: он не знает про идущий запрос и потолок.

### 2. Эффект в `SessionAssets.tsx`

- Внутри эффекта `const refresh = branchPrRefresh(loadBranchPrs)`; `loadBranchPrs` возвращает промис. Проверка `alive` перед `setBranchPrs` остаётся.
- Вместо прямого вызова — `refresh.now()`, в подписке — `refresh.schedule()` после фильтра.
- Очистка: `alive = false; off(); refresh.dispose()`. Она срабатывает при смене репозитория или ветки, при смене `busy` и при размонтировании. Запрос, который уже ушёл, доработает, но результат отбросит `alive`. Отменить сам процесс нельзя: у `gh_pr_list` нет `RequestId`, добавлять его не нужно.
- Переход на другую сессию с той же веткой и репозиторием эффект не перезапускает, и это верно: список у них общий.
- Аргументы `ghPrList`, зависимости эффекта и условие `typeof onIdeEvent === "function"` не меняются.

### 3. Фильтр по репозиторию

Чистая функция рядом с планировщиком:

```ts
/** Whether a change in the repository at `changed` can concern the one at `repo`. */
export function concernsRepo(
  changed: string,
  repo: string | null,
  known: readonly string[] | null,
  windowRoot: string | null,
): boolean;
```

Возвращает `false` только если выполнено всё сразу: `repo` известен; `changed` совпадает с одним из `known`; `changed` — не `repo`; `changed` — не `windowRoot`. Иначе `true`. Пути сравнивать через `samePath` из `@/platform/project`, у обеих сторон срезав завершающий `/`.

Почему так осторожно:

- `taskRepoRoot` бывает `null` или неизвестен, если `vcsRoots` недоступен, и тогда бэкенд сам берёт основной репозиторий.
- Если бэкенд не понял, чей это путь, он шлёт событие с корнем проекта (`emit_vcs_changed` в `crates/ide-host/src/project.rs`). Его пропускать нельзя.

### Ловушка: `rootPaths` не добавлять в зависимости

`rootPaths` и `gitRoots` пересоздаются на каждый `vcsChanged`: соседний эффект заново читает корни. Если добавить их в зависимости, эффект будет перезапускаться на каждое событие и грузить сразу, и правка потеряет смысл. Поэтому:

- держим `const knownRoots = useRef(rootPaths)` и обновляем его в отдельном `useEffect`, по образцу `latestRevision` в этом же файле;
- читаем `knownRoots.current` только в обработчике события. Чтение ref во время рендера запрещает линт (`react/refs`);
- `windowRoot` — строка, её в зависимости добавить можно.

## Инварианты

- На один запуск эффекта — не больше одного идущего запроса и одного отложенного.
- Событие во время запроса не теряется.
- Первая загрузка, смена ветки и смена `busy` — без задержки.
- После размонтирования нет ни таймеров, ни `setState`.

## Не трогать

- Эффект, который читает `knownGitVcsRoots`, файл `originRemote.ts`, другие подписки на `vcsChanged`.
- Rust, `src/bindings.ts`, тексты и вёрстку.

## Спека

Delta не нужна, `skip_specs: true`. Состав списка, вид и момент первой загрузки прежние; меняется только число фоновых запросов. Обновление после push приходит на несколько секунд позже, но срока мы нигде не обещали.

## Риски

- Тесты с настоящими таймерами, которые ждали перезагрузку сразу после `vcsChanged`, могут упасть. В `SessionAssets.test.tsx` мы таких не увидели.
- Две вкладки на одной ветке по-прежнему делают по своему запросу. Это вне объёма.
