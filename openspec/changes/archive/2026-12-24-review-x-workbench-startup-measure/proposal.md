# Замерить холодный старт воркбенча и решить, нужна ли ленивая загрузка фич

Тип — исследование (производительность старта). Решение о переделке регистрации фич здесь не принимаем: сначала замеры, по ним отдельный proposal. Код не предлагаем и не меняем.

## Проблема

Ревью (12-7) нашло, что до первого кадра воркбенч статически подтягивает почти все фичи. Влияет ли это на время старта, не знаем.

1. `src/main.tsx` для окна воркбенча делает `await import("./workbenchBoot")` (последняя ветка файла) и ждёт `bootWorkbenchWindow()`.
2. `src/workbenchBoot.ts` статически импортирует `./features` (первая строка), а `src/features/index.ts` (220 строк) статически импортирует `activate` каждой фичи.
3. Метка `markStartup("script")` ставится в начале `initializeWorkbenchWindow`, то есть после загрузки и выполнения всего этого графа модулей (`workbenchBoot.ts:13`). Отдельно выполнение графа не измеряется: время до метки «script» включает и загрузку, и выполнение всех модулей.
4. Затем грузятся настройки (метка `settings`), `activateFeatures()` вызывает `activate()` всех фич (метка `features`, `workbenchBoot.ts:39`), после первого кадра пишется `workbench painted` (`src/platform/startupTiming.ts:28-38`).
5. Отчёт 12 прошёл по статическим импортам от `workbenchBoot.ts` и насчитал около 2050 модулей (включая CodeMirror, `@codemirror/merge`, `lang-java`, `lang-javascript` и `marked` через `readAloud.ts`). Независимый подсчёт Codex упрощённым обходом дал 1643. Ни одно число мы не воспроизвели, и ни одно не описывает релизный бандл: Rollup склеивает модули в чанки, число файлов на диске и число модулей графа не совпадают.
6. Здесь расходится: подозрение на «лишнюю работу до первого кадра» есть, а цифры, сколько времени это занимает, нет. Что на старте дорого — загрузка, разбор, выполнение модулей или `activate()` — неизвестно.

Где именно проблема: нет замера, который отделяет цену загрузки и выполнения модулей от цены `activate()` и остального старта.

## Что меняем

Ничего в коде. Делаем замеры и по ним пишем итог (в этот proposal или в новый change):

- Таймлайн WebKit (Web Inspector) холодного старта: сколько занимают загрузка, разбор и выполнение скриптов до первого кадра.
- Границы динамических импортов в `src/main.tsx`: во сколько обходится ожидание `import("./workbenchBoot")` и что в нём самое тяжёлое.
- Анализ релизного бандла (чанки, их размеры, что попадает в чанк, который грузится на старте); в `vite.config.ts` нет `manualChunks`, чанки делит Rollup.
- Несколько холодных запусков подряд, чтобы видеть разброс; тёплые запуски отдельно.
- Сопоставление с существующими метками `script`, `settings`, `features`, `workbench painted` и бюджетами `startup.*` в `perf/budgets.json`.

## Не меняется

- Регистрация фич, порядок `activate()`, `src/features/index.ts`, `vite.config.ts`.
- Бюджеты и цели `pnpm perf`.
- Всё, что видит пользователь.

## Критерий проверки

- Получены цифры холодного старта релизной сборки на одной машине, минимум несколько запусков, с разбросом. Сейчас таких цифр нет, мы не измеряли.
- Для каждой стадии (загрузка модулей, их выполнение, `activate()`, первый кадр) названа доля общего времени.
- По итогам записано решение: ленивая загрузка редких фич нужна или нет, с числами. Если нужна, пишем отдельный proposal.

## Открытые вопросы

- Какая машина и сборка считаются эталоном (macOS, WebKit, релизный бандл)? На Windows и Linux (другие веб-движки) старт не смотрели.
- Что считаем значимым выигрышем: сколько миллисекунд до первого кадра, чтобы оправдать архитектурную переделку?
- Сколько модулей в графе на самом деле: 2050, 1643 или другое число, и каким способом считать — вопрос второстепенный, если замеры покажут стоимость напрямую.

## Решение

- Решение: берём как change-исследование, отдельно от исправлений кэшей в `review-x-minor-fixes`; объединять нельзя (одна проблема на PR).
- Приоритет: P2, сложность S (по Codex).
- Зависимости: независимо, на неизменном базовом снимке. Архитектурные миграции регистрации фич и стоимость статической регистрации в `src/features/index.ts` согласовывать с этими замерами. Пункт 12-7 из `review-x-minor-fixes` переносится сюда.
- Не проверено: все числа выше (2050, 1643), влияние на время старта, поведение на не-WebKit.

## Текст для GitHub issue

Title: Measure cold start of the workbench window before deciding on lazy loading of features

**Summary**

`src/workbenchBoot.ts` statically imports `src/features/index.ts`, which statically imports every feature's `activate`. A static import-graph walk gives about 2050 modules (an independent walk gave 1643), but we have not measured how much of the cold start this costs, and the counts do not describe the release bundle. This is a measurement task; no code change is proposed yet.

**Steps / Mechanism**

1. `src/main.tsx` runs `await import("./workbenchBoot")` in the workbench branch.
2. `src/workbenchBoot.ts:1` imports `./features`; `src/features/index.ts` imports each feature's `activate` statically.
3. `markStartup("script")` is set at `src/workbenchBoot.ts:13`, after the whole graph is loaded and evaluated, so module cost is not separated from the rest; `settings` (`:21`), `features` (`:39`) and `workbench painted` (`src/platform/startupTiming.ts:35`) follow.
4. `vite.config.ts` has no `manualChunks`; Rollup decides the chunks of the release bundle.

**Expected vs actual**

- Expected: we know how the cold start splits between module load/evaluate, `activate()` and the first frame.
- Actual: no such numbers; the module counts come from source walks, not the release bundle.

**Proposed fix**

None yet. Collect: a WebKit timeline of a cold start, the cost around the dynamic imports in `src/main.tsx`, an analysis of the release bundle chunks, and several cold runs. Decide on lazy loading of rarely used features only from those numbers, in a separate proposal.

**How to verify**

- Cold-start numbers of a release build on one machine, several runs with the spread, per stage, compared with the `startup.*` budgets in `perf/budgets.json`.

## Сверка 2026-12-22

Сверяли с upstream/main 87f5a2882 чтением кода, ничего не запускали. Замеров релизной сборки по-прежнему нет. Если этот раздел расходится с текстом выше, верен он.

- Тему уже ведёт другой автор: PR #12273 (открыт 2026-12-22) откладывает второстепенные фичи и языковые модули. Автор приводит `startup.readyMs` 337 мс на чистом main и 138–155 мс на ветке, начальный JS 562 КБ и 128 КБ gzip. Цифры его, мы не проверяли; это харнесс `perf/`, а не WebKit.
- Пока PR открыт, свой замер не делаем: базовая линия изменится. Если его отклонят, вопрос снова актуален.

## Итог

Дата: 2026-12-24. Код читали на upstream/main 0fa5739f7, ничего не собирали и не запускали.

Вердикт: тема закрыта, свой замер не нужен.

Причина: вопрос был, нужна ли ленивая загрузка фич. На него ответил PR #12273, он в main с 2026-12-23 (9d88d3ff3). Он менял именно старт: `src/features/index.ts`, `src/workbenchBoot.ts`, `vite.config.ts`. `ServicesTree.tsx` в нём нет, этот файл правил другой PR, #12352. По данным автора, старт сократился с 337 до 138–155 мс, начальный JS — с 562 до 128 КБ gzip. Сами не измеряли.

Что осталось реальным, но не стоит PR:

- Замера релизной сборки в WebKit по-прежнему нет: цифры автора получены в `perf/`.
