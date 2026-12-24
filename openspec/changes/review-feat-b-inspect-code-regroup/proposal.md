# Не перегруппировывать все результаты Inspect Code каждые 150 мс во время прогона

Тип — производительность. Нашли при статическом ревью `main`. Путь в коде подтверждён, реальную стоимость на большом проекте не измеряли, поэтому эффект — подозрение.

## Проблема

1. Пользователь запускает Inspect Code на весь проект. На каждое событие `file` обработчик канала вызывает `useInspection.setState({ done })` и взводит таймер `publish` на 150 мс (`src/features/analysis/inspect.ts:226-231`).
2. `InspectionView` подписан на весь стор (`src/features/analysis/InspectionView.tsx:234`), поэтому каждое событие `file` перерисовывает дерево, хотя поменялся только счётчик `done`.
3. Раз в 150 мс `publish()` копирует Map `found` и вызывает `projectResults(found, profileId)`, который применяет профиль ко всем диагностикам всех уже пройденных файлов (`inspect.ts:215-219`).
4. `files` поменялся, и `InspectionView` заново вызывает `groupInspection(files.values())` и `buildInspectionNodes` (`InspectionView.tsx:237`): строит Map и сортирует все группы файлов и все проблемы. В режиме по умолчанию «группировать по инспекции» ещё работает `mergeKinds` (`InspectionView.tsx:114-145`), где внутри цикла стоит `prev.files.find(...)` — квадратично по числу файлов в одной инспекции, — и копируется каждый массив проблем.
5. При отрисовке строк `renderNode` для каждой видимой строки вызывает `isExcluded(n)` (`InspectionView.tsx:258, 283-284`). Для строк уровня severity и инспекции это `nodeProblems(n)`, который разворачивает всё поддерево, часто тысячи проблем.
6. Здесь расходится: работа за прогон растёт как «число сбросов на число уже найденных проблем», то есть примерно квадратично для длинных прогонов, и вся идёт в UI-потоке.

Где именно проблема: результаты на каждом сбросе пересчитываются и группируются с нуля, а не дополняются.

## Что меняем

- Держим сгруппированную структуру в сторе инкрементально: диагностики каждого события `file` добавляем в Map по severity, инспекции и файлу, затронутые группы помечаем на пересортировку.
- `prev.files.find` в `mergeKinds` заменяем на Map.
- Флаг «всё исключено» для узла считаем заранее, при изменении `excluded`, а не в каждой отрисовке строки.
- В `InspectionView` берём поля селекторами, чтобы обновление `done` перерисовывало только строку статуса.

## Не меняется

- Порядок и состав групп, сортировка, счётчики, поведение исключения проблем (Delete, переход к следующей).
- Протокол событий Inspect Code с бэкенда.

## Критерий проверки

- Тест на `groupInspection` и `mergeKinds`: результат на наборе данных совпадает до и после.
- `pnpm perf` со сценарием Inspect Code на фикстуре около 5 тысяч проблем: сравнить long tasks во время прогона до и после. Не измеряли.

## Открытые вопросы

- Насколько это заметно на реальных проектах, не проверяли. Если замер покажет, что узкое место только в `isExcluded` и `mergeKinds`, ограничимся ими без инкрементальной структуры.

## Текст для GitHub issue

Title: Inspect Code regroups and re-sorts all results every 150 ms while a run streams

**Summary**

During an Inspect Code run, every 150 ms the full result set is re-projected through the profile, regrouped and re-sorted on the UI thread, `mergeKinds` does a quadratic `find`, and each visible group row flattens its whole subtree to compute the excluded state. Every `file` event also re-renders the whole view for a `done` counter change. Total work grows roughly quadratically with run length. Found by static review of `main`; the code path is confirmed, actual cost at project scale was not measured (suspected impact).

**Mechanism**

1. Each `file` event calls `useInspection.setState({ done })` and arms a 150 ms `publish` timer (`src/features/analysis/inspect.ts:226-231`).
2. `InspectionView` subscribes to the whole store (`src/features/analysis/InspectionView.tsx:234`), so each event re-renders the tree.
3. `publish()` copies `found` and runs `projectResults` over every file seen so far (`inspect.ts:215-219`).
4. `InspectionView` then runs `groupInspection` / `buildInspectionNodes` (`InspectionView.tsx:237`); in the default group-by-inspection mode `mergeKinds` (`InspectionView.tsx:114-145`) uses `prev.files.find` in a loop and copies every problem array.
5. `renderNode` calls `isExcluded(n)` per visible row (`InspectionView.tsx:258, 283-284`), which for severity/inspection rows flattens the subtree via `nodeProblems`.

**Expected vs actual**

- Expected: streaming results update incrementally; cost per flush is proportional to new results.
- Actual: each flush recomputes and regroups everything found so far.

**Proposed fix**

- Keep grouped results incrementally in the store; mark touched groups dirty.
- Replace `prev.files.find` with a Map.
- Precompute an "all excluded" flag per node when `excluded` changes.
- Use selectors so `done` updates only re-render the status line.

**How to verify**

- Unit tests asserting identical grouping output before/after.
- `pnpm perf` scenario running Inspect Code over a fixture with ~5k problems; compare long tasks. Not measured yet.

## Решение

- Решение: берём с поправкой (сначала замер)
- Приоритет: P2, сложность M (полная перестройка на инкрементальный стор была бы L с высоким риском)
- Что поправить в proposal перед apply: подтверждено частично. `inspect.ts:215–231` повторно применяет профиль ко всем накопленным файлам, `InspectionView.tsx:237` пересобирает дерево при изменении `files`, `nodeProblems()` разворачивает поддерево; но `useMemo` сохраняет группировку при изменении одного `done`. `mergeKinds():114–145` делает линейный `find` только при объединении одной инспекции из разных severity: квадратичный худший случай возможен, общая квадратичность прогона не доказана. Сначала замер отдельно по публикации, группировке, `mergeKinds`, рендеру и исключениям на 5 тыс. проблем, включая смешанные severity. Затем начать с `Map`, изоляции счётчика и устранения повторного обхода исключений. К инкрементальному стору переходить только по результатам замера. Отдельно: в `InspectionView.tsx:323–337` статус и множественные формы собираются английскими строками в JSX, новые сообщения добавлять в оба каталога (`en.json`, `zh.json`).
- Порядок и зависимости: независимо, можно параллельно; подготовку замера вести сразу, выбор оптимизации после результатов. Общие файлы: `src/features/analysis/{inspect.ts,InspectionView.tsx}`.
- Не проверено: заметность задержки.

## Сверка 2026-12-22

Сверяли с upstream/main 87f5a2882 чтением кода, ничего не запускали. Проблема на месте. Если этот раздел расходится с текстом выше, верен он.

- Места: `publish` — `src/features/analysis/inspect.ts:223`, `mergeKinds` — `InspectionView.tsx:114`, группировка — 253, `isExcluded` — 273.
- Подписка на весь стор осталась (`InspectionView.tsx:250`), поэтому каждое событие `file` перерисовывает видимые строки, а `isExcluded` для верхних узлов разворачивает всё поддерево, даже когда `excluded` пуст.
- Дешёвая часть без инкрементального стора: `isExcluded` сразу возвращает `false` при пустом `excluded`, `mergeKinds` ищет файл через `Map`, счётчик `done` живёт в отдельном компоненте. Начинаем с замера.
