# Мелкие находки ревью фронтенда (часть A)

Тип — пакет мелких исправлений с низким приоритетом. Нашли статическим ревью main, в приложении ничего не воспроизводили и не замеряли. Каждый пункт — отдельное issue, текст для каждого ниже.

## Проблема

### 1. Живые регионы озвучивают тикающий таймер каждые 100 мс или 1 с

1. Пользователь запускает SQL-запрос. `ExecutingBar` рисует контейнер с `role="status"`, то есть неявный `aria-live="polite"` (`src/features/database/ResultsView.tsx:887-914`, роль на строке 905).
2. Внутри этого региона лежат подпись и прошедшее время. Таймер `setInterval(…, 100)` (строка 892) обновляет время 10 раз в секунду (`"120 ms"`, `"0.2 s"` и так далее, `formatElapsed` из `src/features/database/resultView.ts:505`).
3. Каждая смена текста в живом регионе — новое объявление. Здесь расходится: скринридер ставит в очередь обновление примерно 10 раз в секунду на всё время запроса и либо говорит без остановки, либо заглушает другие объявления.
4. Баннер агента «Connection lost — probing in Ns» делает то же раз в секунду: `role="status"` и `useNow(1000)` (`src/features/agents/session/SessionComposer.tsx:258`).

Внутри `ExecutingBar` ещё лежит `Spinner`, у которого свой `role="status"` (`src/ui/Spinner.tsx:21`), то есть регион вложен в регион.

Где именно проблема: тикающее время находится внутри живого региона.

## Что меняем

1. Оставляем `role="status"` на стабильной части (подпись), а тикающее время выносим из живого региона или помечаем `aria-hidden="true"`. Если время нужно озвучивать — делаем это грубо, например раз в 10 с, в отдельном визуально скрытом регионе. Вложенный `role="status"` у `Spinner` внутри `ExecutingBar` убираем или делаем декоративным.

## Не меняется

- Внешний вид баннеров и таймеров, частота обновления на экране.
- Логика выполнения SQL-запросов и восстановления агентов.

## Критерий проверки

1. VoiceOver в запущенном приложении: долгий запрос (`SELECT pg_sleep(10)`), слушаем, повторяются ли объявления, до и после. Не проверяли.

## Открытые вопросы

- Пункт 1: какое поведение для озвучки времени выбрать (не озвучивать совсем или раз в N секунд) — решение за мейнтейнером, если важна доступность этой подсказки.

## Текст для GitHub issue

### Issue 1

Title: A11y: live regions announce a ticking timer every 100 ms (SQL execution bar) and every 1 s (agent network banner)

**Summary**

`ExecutingBar` and `WaitingForNetworkBanner` put a constantly changing elapsed/remaining time inside a `role="status"` live region, so screen readers get a new announcement 10 times per second (SQL) or once per second (agent banner). Found by code reading; not checked with VoiceOver.

**Mechanism**

1. Running a SQL statement renders `ExecutingBar` with `role="status"` (`src/features/database/ResultsView.tsx:905`).
2. A `setInterval(…, 100)` (`ResultsView.tsx:892`) updates the elapsed time text inside that region (`formatElapsed`, `src/features/database/resultView.ts:505`).
3. Every text change in a polite live region is queued as an announcement, so the screen reader keeps talking for the whole query or drowns out other announcements.
4. `WaitingForNetworkBanner` does the same with `role="status"` and `useNow(1000)` (`src/features/agents/session/SessionComposer.tsx:258`).
5. `ExecutingBar` also nests a `Spinner` that has its own `role="status"` (`src/ui/Spinner.tsx:21`).

**Expected vs actual**

- Expected: the status is announced once (and optionally at a coarse interval).
- Actual: a ticking timer inside a live region produces continuous announcements.

**Proposed fix**

Keep `role="status"` on the stable label; render the ticking time outside the live region or with `aria-hidden="true"`. If the time should be announced, do it at a coarse step (e.g. every 10 s) in a separate visually hidden region. Drop the nested status role of the spinner inside the bar.

**How to verify**

VoiceOver in the running app: run `SELECT pg_sleep(10)` and listen for repeated announcements before and after. Not run.

## Снято при сверке 2026-12-22

Код сверяли с upstream/main 87f5a2882, ничего не запускали. Номера оставшихся пунктов прежние.

- Пункт 2 (утечка интервала `ElapsedWidget`): исправлено, PR #11446, коммит 6c694a857.

## Решение

- Решение: берём с поправкой
- Приоритет: P2, сложность S
- Что поправить в proposal перед apply: при apply разбить на отдельные PR по пунктам. Пункты:
  - Доступность (P2): берём отдельным PR. Вложенный `Spinner` и обновляемые `role="status"` подтверждены (`ResultsView.tsx:887–914`, `SessionComposer.tsx:258`, `Spinner.tsx:21`). Оставить одно объявление состояния, время вынести из live region, сохранить доступность кнопок.
  - Нарушения правил (локализация, aria-label): берём отдельно от таймера. Два шаблона `Connection lost — … (auto-retry window: …)` есть в `zh.json` и нет в `en.json`; в `executionMarks.ts:256` у кнопки закрытия жёсткий `aria-label="Close"`, tooltip в просмотренном блоке нет.
- Порядок и зависимости: независимо. Агентская часть (`SessionComposer.tsx`) пересекается по фиче с review-feat-a-agent-events-lost-on-snapshot, файлы разные. Общие файлы: `src/platform/locales/text/{en,zh}.json`.
- Не проверено: постановка каждого тика в очередь VoiceOver.
