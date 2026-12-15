# Мелкие находки ревью фронтенда (часть A)

Тип — пакет мелких исправлений с низким приоритетом. Нашли статическим ревью main, в приложении ничего не воспроизводили и не замеряли. Каждый пункт — отдельное issue, текст для каждого ниже.

## Проблема

### 1. Живые регионы озвучивают тикающий таймер каждые 100 мс или 1 с

1. Пользователь запускает SQL-запрос. `ExecutingBar` рисует контейнер с `role="status"`, то есть неявный `aria-live="polite"` (`src/features/database/ResultsView.tsx:839-863`, роль на строке 856).
2. Внутри этого региона лежат подпись и прошедшее время. Таймер `setInterval(…, 100)` (строка 843) обновляет время 10 раз в секунду (`"120 ms"`, `"0.2 s"` и так далее, `formatElapsed` из `src/features/database/resultView.ts:505`).
3. Каждая смена текста в живом регионе — новое объявление. Здесь расходится: скринридер ставит в очередь обновление примерно 10 раз в секунду на всё время запроса и либо говорит без остановки, либо заглушает другие объявления.
4. Баннер агента «Connection lost — probing in Ns» делает то же раз в секунду: `role="status"` и `useNow(1000)` (`src/features/agents/session/SessionComposer.tsx:241-276`).

Внутри `ExecutingBar` ещё лежит `Spinner`, у которого свой `role="status"` (`src/ui/Spinner.tsx:21`), то есть регион вложен в регион.

Где именно проблема: тикающее время находится внутри живого региона.

### 2. ElapsedWidget теряет интервал, когда CodeMirror переиспользует его DOM

Отчёт ревью описывал это как подозрение (два вида на одно состояние). При перепроверке нашли путь проще, по коду, но в приложении его не воспроизводили.

1. Во время выполнения запроса `runField` строит декорации и на каждый пересчёт создаёт новый `new ElapsedWidget(active.startedAt)` (`src/features/database/executionMarks.ts:119`). Пересчёт происходит на любой правке документа, `setAsk` или `setRun`, где активный оператор тот же.
2. Первый экземпляр в `toDOM()` создаёт span, заводит `setInterval(tick, 100)` и кладёт id в `this.timer` (`executionMarks.ts:168-177`).
3. Новый экземпляр с тем же `startedAt` равен старому по `eq` (строка 165). CodeMirror (`@codemirror/view` 6.44, `findWidget`) в этом случае переиспользует старый DOM, но в tile кладёт новый экземпляр виджета. `toDOM` у нового не вызывается, его `this.timer` пустой.
4. Запрос заканчивается, декорация уходит, CodeMirror вызывает `destroy(dom)` у нового экземпляра. Здесь расходится: `clearInterval(undefined)` ничего не чистит, а интервал первого экземпляра продолжает раз в 100 мс писать в отсоединённый span до перезагрузки окна. Каждая такая ситуация добавляет ещё один вечный интервал.

Где именно проблема: таймер привязан к экземпляру виджета, а живёт DOM-узел, который CodeMirror передаёт между экземплярами.

## Что меняем

1. Оставляем `role="status"` на стабильной части (подпись), а тикающее время выносим из живого региона или помечаем `aria-hidden="true"`. Если время нужно озвучивать — делаем это грубо, например раз в 10 с, в отдельном визуально скрытом регионе. Вложенный `role="status"` у `Spinner` внутри `ExecutingBar` убираем или делаем декоративным.
2. Привязываем таймер к DOM-узлу: `WeakMap<HTMLElement, number>`, заполняем в `toDOM`, чистим в `destroy(dom)` (CodeMirror передаёт туда узел).

## Не меняется

- Внешний вид баннеров и таймеров, частота обновления на экране.
- Логика выполнения SQL-запросов и восстановления агентов.

## Критерий проверки

1. VoiceOver в запущенном приложении: долгий запрос (`SELECT pg_sleep(10)`), слушаем, повторяются ли объявления, до и после. Не проверяли.
2. Юнит-тест с `vi.useFakeTimers()`: создаём `ElapsedWidget`, зовём `toDOM()`, затем `destroy(dom)` у второго экземпляра с тем же `startedAt`; ждём `vi.getTimerCount() === 0`. Плюс тест через `EditorView`: правка документа во время выполнения, потом конец выполнения, интервалов не остаётся. На текущем коде должен падать; не писали, не запускали.

## Открытые вопросы

- Пункт 2: путь переиспользования DOM мы прочитали в исходниках `@codemirror/view` 6.44.2 из соседнего клона, в снимке main `node_modules` нет. Версия в `package.json` — `^6.44.2`. В приложении утечку не наблюдали.
- Пункт 1: какое поведение для озвучки времени выбрать (не озвучивать совсем или раз в N секунд) — решение за мейнтейнером, если важна доступность этой подсказки.

## Текст для GitHub issue

### Issue 1

Title: A11y: live regions announce a ticking timer every 100 ms (SQL execution bar) and every 1 s (agent network banner)

**Summary**

`ExecutingBar` and `WaitingForNetworkBanner` put a constantly changing elapsed/remaining time inside a `role="status"` live region, so screen readers get a new announcement 10 times per second (SQL) or once per second (agent banner). Found by code reading; not checked with VoiceOver.

**Mechanism**

1. Running a SQL statement renders `ExecutingBar` with `role="status"` (`src/features/database/ResultsView.tsx:856`).
2. A `setInterval(…, 100)` (`ResultsView.tsx:843`) updates the elapsed time text inside that region (`formatElapsed`, `src/features/database/resultView.ts:505`).
3. Every text change in a polite live region is queued as an announcement, so the screen reader keeps talking for the whole query or drowns out other announcements.
4. `WaitingForNetworkBanner` does the same with `role="status"` and `useNow(1000)` (`src/features/agents/session/SessionComposer.tsx:241-276`).
5. `ExecutingBar` also nests a `Spinner` that has its own `role="status"` (`src/ui/Spinner.tsx:21`).

**Expected vs actual**

- Expected: the status is announced once (and optionally at a coarse interval).
- Actual: a ticking timer inside a live region produces continuous announcements.

**Proposed fix**

Keep `role="status"` on the stable label; render the ticking time outside the live region or with `aria-hidden="true"`. If the time should be announced, do it at a coarse step (e.g. every 10 s) in a separate visually hidden region. Drop the nested status role of the spinner inside the bar.

**How to verify**

VoiceOver in the running app: run `SELECT pg_sleep(10)` and listen for repeated announcements before and after. Not run.

### Issue 2

Title: Database: ElapsedWidget leaks a 100 ms interval when CodeMirror reuses its DOM for an equal widget

**Summary**

`ElapsedWidget` stores its interval id on the widget instance. The decoration is rebuilt with a new instance on every recompute while a statement runs; CodeMirror reuses the old DOM for an `eq` widget but later calls `destroy` on the new instance, which has no timer. The original interval is never cleared. Found by reading `executionMarks.ts` and `@codemirror/view` 6.44.2 sources; not reproduced in the app.

**Mechanism**

1. While a statement runs, the decorations facet creates `new ElapsedWidget(active.startedAt)` on every recompute (`src/features/database/executionMarks.ts:119`): document edits, `setAsk`, `setRun` with the same active statement.
2. The first instance's `toDOM()` starts `setInterval(tick, 100)` and stores it in `this.timer` (`executionMarks.ts:168-177`).
3. A new instance with the same `startedAt` is `eq` to the old one (`executionMarks.ts:165`). CodeMirror's `findWidget` reuses the old DOM and stores the new widget instance in the tile; `toDOM` is not called on it.
4. When the run ends, CodeMirror calls `destroy(dom)` on the new instance; `clearInterval(undefined)` clears nothing. The first interval keeps writing to a detached span every 100 ms until reload.

**Expected vs actual**

- Expected: no intervals remain after a statement finishes.
- Actual: one interval leaks per decoration rebuild with an equal widget during execution.

**Proposed fix**

Tie the timer to the DOM node: a `WeakMap<HTMLElement, number>` set in `toDOM` and cleared in `destroy(dom)`.

**How to verify**

Unit test with `vi.useFakeTimers()`: call `toDOM()` on one instance, `destroy(dom)` on a second `eq` instance, expect `vi.getTimerCount() === 0`; plus an `EditorView` test that edits the document during execution and then ends it. Expected to fail on current code; not written, not run.

## Решение

- Решение: берём с поправкой
- Приоритет: P1, сложность S
- Что поправить в proposal перед apply: при apply разбить на отдельные PR по пунктам. Пункты:
  - Таймер SQL (P1): берём. Привязать таймер к DOM через `WeakMap<HTMLElement, ReturnType<typeof setInterval>>`, очищать в `destroy(dom)`. Не утверждать утечку на каждом пересчёте, она нужна при фактическом переносе DOM (`findWidget` в локальном CodeMirror 6.44.2). Проверить через `EditorView`: завершение запроса, редактирование, несколько представлений.
  - Доступность (P2): берём отдельным PR. Вложенный `Spinner` и обновляемые `role="status"` подтверждены (`ResultsView.tsx:839–863`, `SessionComposer.tsx:241–276`, `Spinner.tsx:21`). Оставить одно объявление состояния, время вынести из live region, сохранить доступность кнопок.
  - Нарушения правил (локализация, aria-label): берём отдельно от таймера. Два шаблона `Connection lost — … (auto-retry window: …)` есть в `zh.json` и нет в `en.json`; в `executionMarks.ts:251` у кнопки закрытия жёсткий `aria-label="Close"`, tooltip в просмотренном блоке нет.
- Порядок и зависимости: независимо. Таймер и доступность SQL лежат в одной фиче Database, но в разных файлах, PR независимые. Агентская часть (`SessionComposer.tsx`) пересекается по фиче с review-feat-a-agent-events-lost-on-snapshot, файлы разные. Прямого пересечения с review-data-db-split-main-thread по `ElapsedWidget` нет. Общие файлы: `src/platform/locales/text/{en,zh}.json`.
- Не проверено: точная сборка снимка CodeMirror и частота воспроизведения утечки; постановка каждого тика в очередь VoiceOver.
