# Мелкие находки ревью ядра и IPC

Тип — исправление бага веб-режима (остался один пункт пакета, номер прежний). Нашли при статическом ревью снимка main. Ничего не собирали, не запускали и не измеряли.

## Проблема

2. Веб-режим: если первое подключение не удалось, страница остаётся пустой, а переподключения продолжаются в фоне.
   1. Страница загрузилась, а WebSocket не открылся: сеть моргнула, сервер как раз перезапускали или обратный прокси не пропускает upgrade. Если сервер ещё не слушает порт, не загрузится и сама страница, это другой случай.
   2. Сокет шлёт `error`. Обработчик ставит `settled = true` и отклоняет начальный промис (`src/platform/webBridge.ts:532-538`). `await initWebRuntime()` на верхнем уровне `src/main.tsx:5` бросает исключение, и загрузка дальше не идёт.
   3. Следом сокет шлёт `close`. Раз `settled` уже `true`, обработчик считает это потерей живой сессии, ставит `status: "reconnecting"` и планирует `connect(false)` с задержкой (`webBridge.ts:521-547`).
   4. Здесь расходится: переподключение может потом пройти, но приложение так и не загрузилось, пользователь видит пустую страницу и должен перезагрузить её сам. То же после начального таймаута в 15 секунд (`webBridge.ts:430-438`): `socket.close()` приводит к тому же `close` с `settled = true`.

Где именно проблема: веб-загрузка не различает «не подключились в первый раз» и «потеряли связь».

## Что меняем

2. Веб-загрузка: различаем неудачное первое подключение и потерю живой сессии. При неудаче первого подключения либо повторяем именно его, показывая экран «подключаемся…», и резолвим промис по `ready`, либо не планируем переподключения и показываем экран ошибки с кнопкой Retry. Новые строки — через каталог текстов (`en.json`, `zh.json`).

## Не меняется

- Поведение веб-режима после успешной загрузки: переподключение живой сессии остаётся как есть.

## Критерий проверки

2. Vitest с фейковым `WebSocket`, который один раз падает, а потом подключается: `initWebRuntime()` резолвится (или показан экран ошибки), а после отклонения не остаётся таймера переподключения.

## Открытые вопросы

- Пункт 2 меняет то, что видит пользователь веб-режима при неудачной загрузке. Нужен ли экран с Retry или достаточно бесконечного повтора с индикатором — решает мейнтейнер.

## Снято при сверке 2026-12-22

- Пункт 1 (копии диагностики): слит в `review-core-remote-diagnostics-coalescing`, там одна и та же функция `coalescing_sink`.
- Пункт 3 (gzip статики): не стоит делать. Файлы из `assets/` отдаются с `immutable` на год (`crates/ide-host/src/web_server/mod.rs:1584`), поэтому сжатие случается один раз на браузер и версию, а режим — `Compression::fast()`. Не замеряли.
- Пункт 4 (поиск привязок): не стоит делать. Слияние keymap уже кэшируется (`src/platform/keymap.ts:296-321`), остались два-три прохода по нескольким сотням коротких строк. Бюджет ввода — 10 мс на клавишу (`perf/budgets.json`), выигрыш в нём, по нашей оценке без замера, не виден. Зато порядок привязок в диспетчере сложный, и сломать его легко.

## Текст для GitHub issue

### 2

Title: Web mode: a failed first connection leaves a blank page while reconnect attempts keep running

**Summary**

If the first WebSocket connection fails (short network blip, server restarting, a proxy that does not pass the upgrade, 15 s timeout), `initWebRuntime()` rejects and boot stops, leaving a blank page. The socket's following `close` event is treated as a lost live session and starts a background reconnect loop that can later succeed, but the app is never booted. Confirmed by code; not reproduced in a browser.

**Mechanism**

1. `src/main.tsx:5` runs `await initWebRuntime()` at module top level.
2. On `error`, the handler sets `settled = true` and rejects the initial promise (`src/platform/webBridge.ts:532-538`); boot stops.
3. The following `close` sees `settled === true`, sets `status: "reconnecting"` and schedules `connect(false)` with backoff (`webBridge.ts:521-547`).
4. The initial 15 s timeout (`webBridge.ts:430-438`) calls `socket.close()` after setting `settled`, which leads to the same reconnect loop.

**Expected vs actual**

- Expected: the user sees either a "connecting…" state that boots the app once the server is ready, or an error screen with Retry; no background loop after a rejected boot.
- Actual: a blank page and a background reconnect loop.

**Proposed fix**

- Distinguish "initial connect failed" from "live connection lost". On initial failure, retry the initial connect itself with a visible connecting screen and resolve on `ready`, or show an error screen with Retry and don't schedule reconnects.

**How to verify**

- Vitest with a fake `WebSocket` that errors once and then succeeds: `initWebRuntime()` resolves (or the error UI is shown), and no reconnect timer remains after a rejection.

## Решение

- Решение: берём с поправкой.
- Приоритет: P2, сложность S

Пункты:

- 2. Веб-загрузка (`src/platform/webBridge.ts`, `src/main.tsx`): ждёт мейнтейнера, P2 / S, принятое решение ниже. `error` или таймаут отклоняет начальный промис, потом `close` запускает бесполезное переподключение, `close` до `ready` без `error` обрабатывается иначе. Отказ редкий, но срывает запуск веб-IDE.

### Принятое решение

- Вариант для веб-загрузки: ограниченные повторы начального handshake, затем экран ошибки с Retry (вариант 3 у Codex). Повторять с `requestedProject`, прекращать попытки при `superseded`. Новые строки добавлять в `en.json` и `zh.json`, кнопка доступна с клавиатуры.
- Почему: восстановление после краткого сбоя и понятный выход при постоянном. Бесконечные повторы дают вечное ожидание, один Retry без автоповтора оставляет лишнее действие пользователю.
- Мейнтейнеру подтвердить: это меняет поведение запуска веб-IDE, нужен label `needs-decision`. Число повторов и интервал в Codex не обоснованы, выбрать при apply.
