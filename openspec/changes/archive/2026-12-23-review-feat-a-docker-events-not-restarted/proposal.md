# Поток событий Docker не перезапускается, если оборвался при работающем демоне

> Берём в работу. Тип — фикс, спека молчала. Решения — в `design.md`, шаги — в `tasks.md`; если текст ниже с ними расходится, верны они. Нашёлся третий путь потери потока: изменение подключения. Вопрос про частоту повторов решён: одна попытка на 10-секундный опрос. Сверено с upstream/main 120038144.

Тип — баг. Нашли статическим ревью main, в приложении не воспроизводили.

## Проблема

1. Пользователь открывает дерево Services, запускается `watch()` (`src/features/services/store.ts:386`). `refresh(id)` получает снимок `ready`. Прошлый снимок был не ready, `wasReady === false`, поэтому вызывается `startEvents(id)` (`store.ts:297`).
2. Поток `docker_events` заканчивается, а демон продолжает работать: разовая ошибка, сбой SSH-туннеля, упавшая команда events. Второй путь: размонтируется последний потребитель `watch()` (например, дерево уезжает в отдельное окно), срабатывает `stopEvents()` (`store.ts:403`), а снимок в сторе так и остаётся `ready`.
3. `finally` в `startEvents` вызывает `refreshSoon(id)` (`store.ts:341`). Либо дерево монтируется снова, и `watch()` вызывает `refresh()`.
4. `refresh` снова получает снимок `ready`. Теперь `wasReady === true`, потому что в сторе лежит старый ready-снимок, и `startEvents` не вызывается. Здесь расходится: поток запускается только на переходе из не-ready в ready, а не по условию «ready, но потока нет».
5. Дальше вид держит только опрос раз в 10 с (`store.ts:395`, условие `!events.has(c.id)`). Запуск, остановка и смена health контейнеров появляются с задержкой до 10 с вместо мгновенной, пока демон не упадёт и не поднимется снова.

Где именно проблема: условие `!wasReady` в `refresh` (`store.ts:297`) — единственное место, где стартует поток.

## Что меняем

- В успешной ветке `refresh` вызываем `startEvents(id)` всякий раз, когда снимок ready. `startEvents` и так выходит сразу, если поток уже есть, нет наблюдателей или соединение отключено (`store.ts:327`).
- Как вариант — дополнительно вызывать `startEvents` из 10-секундного опроса, когда `ready && !events.has(id)`.

## Не меняется

- Интервал опроса (10 с), команды `docker_snapshot` / `docker_events`.
- Поведение при отключённом соединении (Disconnect) и при смене хоста (`resetForHostChange`).

## Вне объёма

- Когда дерево Services подписывается и отписывается (PR #12273).
- Бэкенд Docker и интервал опроса.

## Критерий проверки

- Расширяем `src/features/services/connectionState.test.ts`: `backend.events` один раз завершается (поток кончился), `backend.snapshot` остаётся ready, крутим таймеры. Ждём второй вызов `backend.events`. На текущем коде тест падает (не писали, не запускали).

## Открытые вопросы

- Как часто поток обрывается при живом демоне на практике, не знаем, не замеряли.
- Если демон отвечает на snapshot, но events сразу падает с ошибкой, с фиксом мы будем перезапускать поток на каждом refresh (debounce 250 мс плюс 10-секундный опрос). Нужен ли backoff?

## Текст для GitHub issue

Title: Services: Docker events stream is not restarted after it drops while the daemon stays ready

**Summary**

The Services store starts the `docker_events` stream only on the not-ready to ready transition of a snapshot. If the stream ends while the daemon stays up (or the last watcher unmounts and comes back), the stored snapshot is still `ready`, so the stream is never started again and container changes show up only through the 10 s poll. Found by code reading; not reproduced in the running app.

**Mechanism**

1. `watch()` starts; `refresh(id)` gets a `ready` snapshot with `wasReady === false`, so `startEvents(id)` runs (`src/features/services/store.ts:297`).
2. The `docker_events` stream ends while the daemon is up (transient error, SSH tunnel hiccup), or the last `watch()` consumer unmounts and `stopEvents()` runs (`store.ts:403`) while the stored snapshot stays `ready`.
3. `startEvents`'s `finally` calls `refreshSoon(id)` (`store.ts:341`), or a remount calls `refresh()`.
4. `refresh` gets `ready` again, but `wasReady === true` now, so `startEvents` is skipped.
5. Only the 10 s poll (`store.ts:395`) keeps the view updated until the daemon goes down and up again.

**Expected vs actual**

- Expected: while the daemon is ready and the tree is shown, an events stream is running and container changes appear immediately.
- Actual: after the stream drops once, changes appear with up to 10 s delay.

**Proposed fix**

In `refresh`'s success branch call `startEvents(id)` whenever the snapshot is ready; `startEvents` already returns early if a stream exists, there are no watchers, or the connection is disconnected (`store.ts:327`). Alternatively start it from the poll when `ready && !events.has(id)`. Consider a backoff if `docker_events` fails immediately on a ready daemon.

**How to verify**

Extend `src/features/services/connectionState.test.ts`: make `backend.events` resolve once while `backend.snapshot` stays ready, advance timers, expect a second `backend.events` call. Expected to fail on current code; not written, not run. How often the stream drops in practice was not measured.

## Решение

- Решение: берём с поправкой
- Приоритет: P2, сложность S
- Что поправить в proposal перед apply: при ready восстанавливать отсутствующий поток, но с ограничением частоты повторов. Простое удаление `!wasReady` даёт цикл `events, finally, refreshSoon(250), events` при постоянной ошибке. Сохранить `sessionEpoch`, Disconnect, проверку watchers и отмену таймеров.
- Порядок и зависимости: независимо, можно параллельно. Общий файл `src/features/services/store.ts` (`useRemote.subscribe`, `:371`, сбрасывает Docker при смене сессии), поэтому проверять вместе с review-feat-a-remote-reconnect-single-flight и review-core-remote-channel-leak: переподключение без старых потоков.
- Не проверено: частота такого отказа в реальной работе. Сейчас остаётся опрос раз в 10 секунд, пользователь видит запаздывание.

## Сверка 2026-12-22

Сверяли с upstream/main 87f5a2882 чтением кода, ничего не запускали. Проблема на месте. Если этот раздел расходится с текстом выше, верен он.

- `startEvents` по-прежнему вызывается только при `!wasReady` (`src/features/services/store.ts:295-297`), `stopEvents()` стоит в отписке `watch()` (`store.ts:403`).
- Сейчас скрытое окно Services остаётся смонтированным, поэтому второй путь срабатывает редко: когда дерево размонтируется, например при переносе окна.
- Открытый PR #12273 меняет `ServicesTree.tsx`: `watch()` там зависит от `usePaneShown()`, и отписка происходит при каждом скрытии окна. Если его сольют в таком виде, поток событий будет пропадать после первого же скрытия и показа Services, и останется опрос раз в 10 секунд. Тогда польза этой правки вырастает с низкой до высокой.
- Тест на этот путь: `watch()`, снимок ready, отписка, снова `watch()`; ждём второй вызов `backend.events`. На нынешнем коде, судя по чтению, упадёт.
