# Фичи фронтенда импортируют внутренности друг друга вопреки правилу репо

Тип — архитектура и правило репо. Нашли статическим ревью main, нужен решающий голос мейнтейнера.

## Проблема

1. В `CLAUDE.md` правило: «Frontend features never import each other; communicate via actions, contributions and services».
2. Линт это правило не проверяет: в `.oxlintrc.json` нет `no-restricted-imports` на `@/features/*`.
3. Автор фичи импортирует нужный кусок напрямую из чужой фичи, ревью это не ловит. Здесь расходится: мы насчитали grep'ом около 181 ссылки вида `"@/features/<другая>` из `src/features/<своя>` (статические и динамические импорты, подсчёт грубый). Больше всего:
   - `github` в `vcs` — 43;
   - `agents` в `settings` — 25, в `vcs` — 4 (`agents/session/ChangesTab.tsx`), в `viewers` — 1 (`agents/Markdown.tsx:29`);
   - `services` в `run` — 6, в `settings` — 3, в `debugger` — 3, в `remote-dev` — 2;
   - `plugins` в `settings`, `run`, `database`, `templates`, `vcs` — 12;
   - `app` в `build`, `database`, `run`, `templates`, `terminal`, `welcome` — 12;
   - `vcs` в `viewers`, `project-tree`, `search` (`vcs/logStore.ts:25` — `@/features/search/bookmarks/store`), `vim`, `settings`, `app` — 11 (`vcs/ignore.ts:4` — `@/features/project-tree/store`);
   - `debugger` в `run` — 6 (`debugger/ui/DebugConsole.tsx:50-53`);
   - `remote-dev` в `perf` — 4; `build`, `logcat`, `dotnet` в `run`; `notebook` в `debugger` и `viewers`; `plots` в `viewers`; `settings` в `plugins`, `search`, `todo`, `vim`.
4. К чему это ведёт:
   - циклы порядка инициализации модулей: несколько сторов подписываются при импорте (например, `services/store.ts:371`);
   - рефакторинг одной фичи молча ломает другую;
   - фичу нельзя загрузить лениво.

Где именно проблема: правило есть только текстом, и нарушения копятся без проверки.

## Что меняем

Массово не переписываем. Предлагаем два шага:

1. Правило `no-restricted-imports` в `.oxlintrc.json` (импорт `@/features/*` изнутри `src/features/<другая>`) со списком исключений из текущих импортов, чтобы число нарушений могло только уменьшаться.
2. По мере работы переносим то, что на деле общее (компоненты форм настроек, `run/links`, `run/segments`, `vcs/diffInput`), в `src/ui` / `src/platform` или выставляем сервисом через `src/workbench/contributions.ts`.

## Не меняется

- Поведение приложения: на первом шаге меняется только конфиг линта.
- Структура фич и пути импорта, пока мейнтейнер не решит иначе.

## Критерий проверки

- После шага 1 `pnpm lint` падает на новом межфичевом импорте и проходит на текущем коде. Не запускали.

## Открытые вопросы

- Нужна метка `needs-decision` и решение мейнтейнера. По `CLAUDE.md` реструктуризацию делаем только после такого решения: подходит ли список исключений, или правило формулируем иначе (например, разрешаем импорт только публичного `index.ts` фичи).
- Считается ли `features/app` композиционным слоем, которому можно импортировать другие фичи?
- Нарушения есть и вне зоны этого ревью: `plots` импортирует из `viewers`, `viewers` — из `plugins` и `vcs`, `settings`, `welcome`, `project-tree`, `terminal`, `vim`, `dotnet` тоже. Issue стоит заводить на весь `src/features`, а не на часть.
- Подсчёт grep'ом грубый (по строке `"@/features/<имя>`); многострочные `import` с путём на отдельной строке он учитывает, ре-экспорты считает как импорты. Точное число не проверяли.

## Текст для GitHub issue

Title: Frontend: features import each other's internals despite the "features never import each other" rule

Labels: `needs-decision`

**Summary**

`CLAUDE.md` says frontend features never import each other and communicate via actions, contributions and services. Nothing enforces it, and a rough grep finds about 181 references of the form `"@/features/<other>` from inside `src/features/<feature>` (static and dynamic imports; count not exact). This needs a maintainer decision before any restructuring.

**Where (largest groups)**

1. `github` from `vcs`: 43.
2. `agents` from `settings`: 25; from `vcs`: 4 (`agents/session/ChangesTab.tsx`); from `viewers`: 1 (`agents/Markdown.tsx:29`).
3. `services` from `run` (6), `settings` (3), `debugger` (3), `remote-dev` (2).
4. `plugins` from `settings`, `run`, `database`, `templates`, `vcs`: 12.
5. `app` from `build`, `database`, `run`, `templates`, `terminal`, `welcome`: 12.
6. `vcs` from `viewers`, `project-tree` (`vcs/ignore.ts:4`), `search` (`vcs/logStore.ts:25`), `vim`, `settings`, `app`: 11.
7. `debugger` from `run`: 6 (`debugger/ui/DebugConsole.tsx:50-53`).
8. Smaller: `remote-dev` from `perf`; `build`, `logcat`, `dotnet` from `run`; `notebook` from `debugger`/`viewers`; `plots` from `viewers`; `viewers` from `plugins`/`vcs`; `settings` from `plugins`, `search`, `todo`, `vim`; `welcome` from `remote-dev`.

**Why it matters**

- Module-init order cycles: several stores subscribe at import time (e.g. `src/features/services/store.ts:371`).
- A refactor in one feature silently breaks another.
- Lazy loading a feature becomes impossible.

**Expected vs actual**

- Expected: cross-feature communication goes through actions, contributions and services, as the repo rule says.
- Actual: direct imports into other features' stores and components are common and growing without a check.

**Proposed fix (for decision)**

1. Add `no-restricted-imports` to `.oxlintrc.json` (pattern `@/features/*` from inside a different `src/features/<feature>`) with an allowlist of the current imports, so the count can only go down.
2. Gradually move what is really shared (settings form components, `run/links`, `run/segments`, `vcs/diffInput`) to `src/ui` / `src/platform`, or expose it as a service in `src/workbench/contributions.ts`.

Questions for the maintainer: is an allowlist acceptable, or should only a feature's public `index.ts` be importable? Is `features/app` a composition layer that may import other features?

**How to verify**

After step 1, `pnpm lint` fails on a new cross-feature import and passes on current code. Not run.

## Решение

- Решение: берём с поправкой, только первый этап (проверка новых нарушений); миграцию ведём отдельными change'ами позже
- Приоритет: P2, сложность L суммарно (первый этап S–M)
- Что поправить в proposal перед apply: оставить в объёме первый этап. PR 1: проверка новых зависимостей через TypeScript AST (используем уже имеющийся `typescript`), подключить к `pnpm lint` или CI; распознавать относительные пути, `@/`, реэкспорты, динамические и типовые импорты, проверять принадлежность обоих файлов конкретной фиче (один глобальный `no-restricted-imports` не подходит). PR 2: список исключений с точностью до файла-источника, целевого модуля и вида зависимости; новые связи и рост допустимого числа запрещены, устаревшие исключения удаляются; тесты и моки отдельным списком. Число нарушений по текстовому подсчёту: 181 ссылка в 100 файлах, из них 93 в 49 файлах вне тестов; точное число по AST не проверяли. Пункт про импорт `plots/PlotsView.tsx` в `viewers/ImageViewer` переносим сюда из review-feat-b-minor-fixes (пункт 5).
- Порядок и зависимости: проверку внедряем до миграций, исключения сокращаем в каждом следующем PR. Plots-миниатюры из review-feat-b-minor-fixes менять после вынесения `ImageViewer` из зависимости между фичами. Не менять один общий контракт несколькими PR одновременно. Общие файлы: `src/platform/layerBoundaries.test.ts`, `package.json`, `src/workbench/contributions.ts`. Миграцию согласовать с review-x-minor-fixes (регистрация `src/features/index.ts`, замеры startup) и review-x-build-console-batch-append (перенос `run/links`, `run/segments`), учесть review-net-session-prs-debounce.
- Не проверено: точное число зависимостей по AST, конкретный сбой инициализации и рост времени запуска из-за `services/store.ts:371`, возможность ленивой загрузки всех затронутых модулей.

### Принятое решение

- Первый этап: только проверка, запрещающая новые межфичевые импорты, список исключений с точностью до файла. Миграцию по областям (run, perf, settings, VCS, остальные) ведём отдельными change'ами позже; здесь их не делаем.
- Правило из CLAUDE.md сохраняем без исключений, в том числе для публичных `index.ts` чужих фич и для `features/app`.
- Мейнтейнеру подтвердить: что первый этап принимается независимо от миграции; если когда-нибудь понадобится разрешить публичные `index.ts` или исключение для App, это отдельный `needs-decision`.

## Сверка 2026-12-22

Сверяли с upstream/main 87f5a2882 чтением кода, ничего не запускали. Проблема на месте. Если этот раздел расходится с текстом выше, верен он.

- Нынешний подсчёт по строке `"@/features/<другая>` вне тестов: 96 ссылок в 51 файле. Больше всего `github` в `vcs` — 32, `agents` в `settings` — 18, `remote-dev` в `perf` — 6, `app` в `vcs` — 4, `debugger` в `run` — 4.
- Образец проверки уже есть: `src/platform/layerBoundaries.test.ts` запрещает импорты вверх между слоями и держит список исключений. Связи между фичами он не проверяет.
- Пользователь разницы не увидит. Без решения мейнтейнера не начинаем.

## Итог

Дата: 2026-12-24. Код читали на upstream/main 0fa5739f7, ничего не собирали и не запускали.

Вердикт: не делаем.

Причина: пользователь разницы не увидит, а начинать без решения мейнтейнера нельзя.

Что осталось реальным, но не стоит PR:

- Фичи по-прежнему импортируют друг друга вопреки правилу репозитория, а проверки на это нет. Образец для неё — `src/platform/layerBoundaries.test.ts`.
