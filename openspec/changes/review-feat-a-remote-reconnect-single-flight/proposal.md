# Автопереподключение к удалённому хосту может запустить два reconnectRemote() одновременно

Тип — баг. Гонку нашли статическим ревью main. Что бэкенд делает с двумя одновременными `connectOrReplace`, не проверяли.

## Проблема

1. Удалённое окно теряет соединение. Обработчик `remoteConnectionLost` в `installReconnect` ставит `lost` и запускает `retry(host, run)` (`src/features/remote-dev/reconnect.ts:143`). `retry` ждёт 2 с перед первой попыткой (`RETRY_DELAYS_MS`, строка 15).
2. За эти 2 с сеть возвращается. Браузер шлёт `online`, или пользователь кликает в окно и приходит `focus` (`reconnect.ts:166-167`). `tryPassiveReconnect` видит `lost && !reconnecting` и вызывает `reconnectRemote()` (`reconnect.ts:122-129`). Тот ставит `reconnecting = true` и запускает `connectOrReplace(…)` (`src/platform/remote.ts:412-423`).
3. Ожидание в `retry` заканчивается. `retry` проверяет только `run === generation` и `lost === host` (`reconnect.ts:98`), а `reconnecting` не смотрит. Пока пассивная попытка ещё подключается, `lost` всё ещё равен хосту, и `retry` вызывает `reconnectRemote()` второй раз. Здесь расходится: параллельно идут два `connectOrReplace` и два `attachRemote`. Каждый делает `useProject.setState({ project: null })`. Кто закончит первым, сбросит `reconnecting = false`, пока второй ещё работает, и статус-бар и `reconnectNow` слишком рано видят «не переподключаемся».
4. Чего ждём, без проверки: на хосте одно соединение заменит другое (`connectOrReplace`), окно подключится дважды (проект перезагрузится дважды), а от заменённого соединения, возможно, придёт лишний `remoteConnectionLost`.

`reconnectNow` (`reconnect.ts:66`) проверяет `reconnecting`, фоновый `retry` — нет. В самом `reconnectRemote` защиты от повторного входа тоже нет.

Где именно проблема: `retry` после ожидания не проверяет, что переподключение уже идёт, а `reconnectRemote` не single-flight.

## Что меняем

- Делаем `reconnectRemote` single-flight: держим промис текущей попытки и отдаём его параллельным вызовам.
- В `retry` пропускаем попытку, если `useRemote.getState().reconnecting` уже true.

## Не меняется

- Задержки повторов (2, 5, 15 с) и пассивный опрос раз в 60 с.
- Диалог подтверждения в `reconnectNow` при несохранённых правках и при перехвате сессии.

## Критерий проверки

- Юнит-тест для `installReconnect` (рядом уже есть `src/features/remote-dev/reconnect.test.ts`): управляемый `wait`, мок `connectOrReplace`, который не завершается. Шлём `remoteConnectionLost`, потом `online`, потом отпускаем `wait`. Ждём один вызов `connectOrReplace`; на текущем коде их два. Тест не писали, не запускали.

## Открытые вопросы

- Что именно происходит на `openidea-server` при двух одновременных `connectOrReplace` с одного окна, не проверяли. Шаг 4 — наше ожидание по коду фронтенда.

## Текст для GitHub issue

Title: Remote dev: automatic reconnect can run two `reconnectRemote()` calls at once

**Summary**

After a remote connection is lost, the background `retry` loop and the passive `online`/`focus` reconnect can both call `reconnectRemote()`. `retry` does not check `reconnecting` after its wait, and `reconnectRemote` has no single-flight guard, so two `connectOrReplace` + `attachRemote` sequences can run in parallel. The race is confirmed by code reading; the backend effect of two concurrent `connectOrReplace` calls is suspected, not checked.

**Mechanism**

1. `remoteConnectionLost` sets `lost` and starts `retry(host, run)` (`src/features/remote-dev/reconnect.ts:143`), which waits 2 s first (`RETRY_DELAYS_MS`, `reconnect.ts:15`).
2. During the wait the network returns; `online` or `focus` fires (`reconnect.ts:166-167`). `tryPassiveReconnect` sees `lost && !reconnecting` and calls `reconnectRemote()` (`reconnect.ts:122-129`), which sets `reconnecting = true` and calls `connectOrReplace` (`src/platform/remote.ts:412-423`).
3. The wait ends. `retry` checks only `run === generation` and `lost === host` (`reconnect.ts:98`); `lost` is still set, so it calls `reconnectRemote()` again.
4. Two `connectOrReplace`/`attachRemote` run concurrently, each sets `project: null`, and the first to finish sets `reconnecting = false` while the other is still running.
5. Suspected, not verified: one connection replaces the other on the host, the window attaches twice, and the replaced connection may emit a spurious `remoteConnectionLost`.

`reconnectNow` (`reconnect.ts:66`) already guards on `reconnecting`.

**Expected vs actual**

- Expected: at most one reconnect attempt at a time.
- Actual: the background retry and the passive reconnect can overlap.

**Proposed fix**

Make `reconnectRemote` single-flight (keep the in-flight promise and return it to concurrent callers), and skip the attempt in `retry` when `useRemote.getState().reconnecting` is true.

**How to verify**

Unit test for `installReconnect` (next to `src/features/remote-dev/reconnect.test.ts`) with a controllable `wait` and a pending mocked `connectOrReplace`: emit `remoteConnectionLost`, dispatch `online`, release the wait, expect one `connectOrReplace` call (two on current code). Not written, not run; not reproduced against a real `openidea-server`.

## Решение

- Решение: берём с поправкой
- Приоритет: P1, сложность M
- Что поправить в proposal перед apply: два успешных `attachRemote` не подтверждены, `src-tauri/src/remote_dev.rs` уже использует поколение попыток и отклоняет устаревшую публикацию. Подтверждена гонка в `remote.ts:412–423`: `retry` не проверяет идущую попытку, `online` и `focus` запускают пассивное подключение, первая завершившаяся попытка может преждевременно сбросить `reconnecting`. Делать общий promise в пределах сессии, проверять актуальность перед очисткой проекта и состоянием завершения, фоновому retry присоединяться к текущей попытке. Учесть `switchRemoteTransport`, он тоже использует `reconnecting`. Тест нужен на уровне `remote.test.ts` с задержанным `remoteConnect`: `reconnect.test.ts` мокает сам `reconnectRemote`.
- Порядок и зависимости: независимое P1, можно параллельно. Общие файлы: `src/platform/{remote.ts,remote.test.ts}`, `src/features/remote-dev/{reconnect.ts,reconnect.test.ts}`. Совместно проверять с review-feat-a-docker-events-not-restarted, review-core-remote-channel-leak (очистка каналов при reconnect), review-net-ssh-dead-link-detection (повторные lost, восстановление после сна). Прямого конфликта с review-core-remote-diagnostics-coalescing нет.
- Не проверено: повторная загрузка проекта, дополнительный lost, потеря правок.
