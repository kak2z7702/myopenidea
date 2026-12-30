# Убрать лишнюю работу UI-потока во время прогона Inspect Code

Тип — производительность. Нашли при статическом ревью `main`, 2026-12-24 измерили на отдельном стенде (раздел «Замер 2026-12-24»). На обычных данных до 5 тысяч проблем задержка незаметна. Заметный фриз есть только тогда, когда одна инспекция приходит с разными severity в тысячах файлов.

## Проблема

1. Пользователь запускает Inspect Code на весь проект. На каждое событие `file` обработчик канала вызывает `useInspection.setState({ done })` и взводит таймер `publish` на 150 мс (`src/features/analysis/inspect.ts`).
2. `InspectionView` подписан на весь стор (`src/features/analysis/InspectionView.tsx`), поэтому каждое событие `file` перерисовывает дерево, хотя поменялся только счётчик `done`. Группировку при этом сохраняет `useMemo`, но `InspectionView` передаёт в `Tree` новые функции `getKey` и `isExpandable`, и `Tree` заново строит список всех раскрытых строк, а не только видимых. Здесь первая проблема: в обычном прогоне на 5 тысяч проблем эти перерисовки занимают втрое больше времени, чем все публикации вместе.
3. Раз в 150 мс `publish()` копирует Map `found` и вызывает `projectResults`, а `InspectionView` заново группирует и сортирует всё найденное. На 5 тысячах проблем это около 6 мс на публикацию, на 20 тысячах — около 30 мс, вместе с рендером около 40 мс. Эту часть не меняем.
4. В режиме по умолчанию «группировать по инспекции» работает `mergeKinds`. Если инспекция уже встречалась с другой severity, он для каждого её файла ищет пару через `prev.files.find(...)`. Здесь вторая проблема: время растёт квадратично по числу файлов такой инспекции. На 20 тысячах проблем одна публикация занимает от 0,3 до 0,9 с.

Где именно проблема: счётчик `done` перерисовывает всё дерево, а `mergeKinds` ищет файл перебором. Отдельный компонент для счётчика и поиск через `Map` закрывают обе.

## Что меняем

- В `mergeKinds` ищем файл через `Map` по пути вместо `prev.files.find`.
- Строку статуса с прогрессом выносим в отдельный компонент. `InspectionView` берёт поля стора селекторами, без `done` и `total`, поэтому событие `file` перерисовывает только статус.

## Не меняется

- Порядок и состав групп, сортировка, счётчики, поведение исключения проблем (Delete, переход к следующей).
- Текст и вид строки статуса.
- Протокол событий Inspect Code с бэкенда.
- Публикация раз в 150 мс и полная группировка на каждой публикации. Инкрементальный стор не делаем: на 5 тысячах проблем он не нужен, а на 20 тысячах публикация лишь на границе заметности.
- `isExcluded`: он считается только для видимых строк и стоит сотые доли миллисекунды.

## Критерий проверки

- Тест на `mergeKinds` со смешанными severity: одна инспекция приходит как error, warning и info, часть файлов общая для разных severity, часть нет. Состав, порядок и счётчики такие же, как до правки.
- Тест на `InspectionView`: при изменении одного `done` строка статуса обновляется, а дерево не перерисовывается.
- Замер до и после в WebKit на одной машине: перерисовка на `done` и `mergeKinds` в худшем случае. Ориентир — числа из раздела «Замер 2026-12-24».

## Открытые вопросы

- Как часто языковые серверы дают одну инспекцию с разными severity в тысячах файлов, не проверяли. От этого зависит, насколько полезна правка `mergeKinds`.

## Текст для GitHub issue

Title: Inspect Code re-renders the whole results tree for every inspected file, and merging mixed-severity inspections is quadratic

**Summary**

During an Inspect Code run, every `file` event re-renders the whole results view although only the `done` counter changed. Separately, `mergeKinds` looks up files with a linear `find`, which is quadratic when one inspection is reported with different severities across many files. With typical results of up to 5k problems the delay is not noticeable (longest task about 20 ms), but the UI thread does more than twice the necessary work. With one inspection reported at mixed severities across 10–20k files, each flush blocks the UI thread for 0.3–0.9 s.

**Mechanism**

1. Each `file` event calls `useInspection.setState({ done })` (`src/features/analysis/inspect.ts`).
2. `InspectionView` subscribes to the whole store, so each event re-renders it. The grouping is memoized, but `Tree` receives new `getKey` / `isExpandable` functions and rebuilds its list of all expanded rows, not just the visible ones.
3. Every 150 ms `publish()` updates `files` and the results are regrouped. In the default group-by-inspection mode `mergeKinds` calls `prev.files.find` for every file of an inspection already seen with another severity.

**Measurements**

Standalone production build of the real view and store in Playwright WebKit on an Apple M4, synthetic data, before / after the proposed fix:

- Re-render on one `file` event, 5k problems: 1.5 / 0.6 ms; 20k problems: 3.6 / 0.5 ms.
- UI thread busy during a 20 s run with 5k problems: 5.7 / 2.5 s.
- `mergeKinds`, one inspection, errors and warnings in different files: 5k problems 51 / 1.6 ms; 20k problems 783 / 6.9 ms.

Not measured in the full desktop app or with real language servers. We have not checked how often servers report one inspection at mixed severities across thousands of files.

**Expected vs actual**

- Expected: a `done` update re-renders only the status line; merging is linear in the number of files.
- Actual: a `done` update re-renders the whole view; merging mixed severities is quadratic.

**Proposed fix**

- Look files up through a Map by path in `mergeKinds`.
- Move the status line into its own component and select store fields in `InspectionView` without `done` and `total`.

**How to verify**

- Unit test for `mergeKinds` with mixed severities: identical groups, order and counts before and after.
- Component test: changing only `done` updates the status line and does not re-render the tree.
- Compare the re-render and `mergeKinds` timings before and after in WebKit.

## Решение

- Решение: берём часть, две правки из раздела «Что меняем».
- Приоритет: P3, сложность S.
- Порядок и зависимости: независимо, можно параллельно. Обе правки в `src/features/analysis/InspectionView.tsx`.
- Отдельно, не в этом change: статус и множественные формы в `InspectionView.tsx` собираются английскими строками в JSX. Новые сообщения добавляем в оба каталога (`en.json`, `zh.json`).

## Сверка 2026-12-22

Сверяли с upstream/main 87f5a2882 чтением кода, ничего не запускали. Проблема на месте. Числа и выводы — в разделе «Замер 2026-12-24», при расхождении верен он.

- Места: `publish` — `src/features/analysis/inspect.ts:223`, `mergeKinds` — `InspectionView.tsx:114`, группировка — 253, `isExcluded` — 273.
- Подписка на весь стор осталась (`InspectionView.tsx:250`), поэтому каждое событие `file` перерисовывает дерево.

## Замер 2026-12-24

Вывод: берём часть, P3. Обычный прогон до 5 тысяч проблем не тормозит: самая длинная задача 16–23 мс, заметной считаем задачу дольше 50 мс. Отдельный компонент статуса снимает больше половины нагрузки на UI-поток, а `Map` в `mergeKinds` убирает фризы при смешанных severity.

### Как мерили

- Код upstream/main b29db1b41. Настоящие `runInspection`, `InspectionView` и функции группировки в отдельной странице, production-сборка Vite, WebKit из Playwright, Apple M4. Chromium — для сверки.
- Tauri заменили заглушкой, каждое событие приходит отдельной задачей. Занятость UI-потока включает JS, layout и отрисовку, собственный шум метода около 3,5%.
- «После» — временная сборка с двумя правками и ранним `false` в `isExcluded`. Сборка с одним этим ранним `false` в обычном прогоне не отличалась от исходной, поэтому его не берём.
- Данные синтетические. Обычные: проблемы примерно в 40% файлов, в среднем около 4 на файл, 45 инспекций, у пяти из них severity смешанные. На 1, 5 и 20 тысяч проблем приходится 639, 3017 и 12240 файлов.
- Худший А: одна инспекция, в каждом файле error и warning. Худший Б: одна инспекция, error и warning в разных файлах.
- Предела числа проблем или файлов в `inspect_code`, `inspect_files`, `inspect.ts` и `scope.ts` нет, поэтому 20 тысяч достижимы.

### Отдельные шаги, медиана в мс, до / после

Одно число — правки этот шаг не затрагивают.

| Шаг                                      | 1 тыс.      | 5 тыс.      | 20 тыс.   |
| ---------------------------------------- | ----------- | ----------- | --------- |
| Публикация (копия Map, `projectResults`) | 0,16        | 1,1         | 3,5       |
| Группировка целиком, обычные данные      | 0,7 / 0,7   | 4,7 / 4,6   | 26 / 25   |
| `mergeKinds`, обычные данные             | 0,16 / 0,16 | 0,96 / 0,88 | 5,3 / 3,8 |
| `mergeKinds`, худший А                   | 0,66 / 0,16 | 16 / 0,84   | 246 / 4,4 |
| `mergeKinds`, худший Б                   | 2,0 / 0,3   | 51 / 1,6    | 783 / 6,9 |
| Перерисовка на `done`                    | 0,94 / 0,56 | 1,5 / 0,62  | 3,6 / 0,5 |
| То же, дерево раскрыто целиком           | 1,1 / 0,58  | 2,5 / 0,62  | 8,2 / 0,5 |

`isExcluded` на 24 строки при пустом `excluded` стоит 0,02 мс на обычных данных и до 0,56 мс в худших. Если исключена целиком инспекция на 20 тысяч проблем, выходит до 6,5 мс.

### Прогон потоком, до / после

| Сценарий                               | UI-поток занят | Самая длинная задача, мс | Задач дольше 50 мс |
| -------------------------------------- | -------------- | ------------------------ | ------------------ |
| Обычные, 5 тыс., 150 файлов/с, 20 с    | 28 / 12%       | 20 / 23                  | 0 / 0              |
| Обычные, 20 тыс., 300 файлов/с, 42 с   | 78 / 20%       | 49 / 49                  | 0 / 0              |
| Обычные, 20 тыс., 100 файлов/с, хвост  | 67 / 27%       | 59 / 52                  | 2–3 / 0–1          |
| Обычные, 20 тыс., 10 файлов/с, хвост   | 29 / 25%       | 53 / 61                  | 0–1 / 1–2          |
| Худший Б, 5 тыс., 100 файлов/с, хвост  | 54 / 14%       | 76 / 19                  | 44 / 0             |
| Худший А, 20 тыс., 100 файлов/с, хвост | 96 / 25%       | 352 / 46                 | 18 / 0             |
| Худший Б, 20 тыс., 100 файлов/с, хвост | 100 / 31%      | 910 / 66                 | 29 / 36            |

- «Хвост» — последние 5–20% файлов, когда почти всё уже найдено.
- Полный прогон на 20 тысяч и худшие случаи гоняли по одному разу, остальное по 2–3 раза.
- На 20 тысячах публикация с рендером занимает около 40 мс и до, и после. Наши правки её не ускоряют.

Группировка до и после совпала на всех 10 наборах данных, включая набор с тремя severity у одной инспекции. С правками прошли 20 тестов (`InspectionView`, `inspect`, `inspectionByName`) и проверка типов.

### Не проверяли

- Приложение целиком в Tauri, настоящий IPC и настоящие языковые серверы.
- Распределение проблем на реальных проектах: наше придумано.
- Медленные машины. Навскидку, на процессоре вдвое медленнее обычные 5 тысяч проблем дадут задачи по 40–45 мс, то есть у порога заметности.
- Прогон со скрытым окном Inspection Results.
- Линт и полный `pnpm test` с правками.
