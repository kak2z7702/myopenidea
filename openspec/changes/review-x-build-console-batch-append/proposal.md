# Консоль сборки копирует весь буфер на каждое событие вывода

Тип — производительность. Находка статического ревью снимка main (отчёты 12-3 и 10-5). Мы ничего не собирали, не запускали и не замеряли.

## Проблема

1. Бэкенд сборки (`ide-build`) запускает внешний процесс и на каждую строку его вывода шлёт отдельное событие `BuildEvent::Output` с текстом `"{line}\n"` (`crates/ide-build/src/compile/mod.rs:1019-1025`; для внутренних действий — `mod.rs:978` и `structure.rs:1107`). Каждое найденное сообщение компилятора уходит отдельным `BuildEvent::Message` (`mod.rs:1014`).
2. Окно Build на фронтенде (`src/features/build/store.ts`) складывает события в очередь и раз в 16 мс вызывает `flush` (`store.ts:433-451`). Так же устроен второй путь, сборка перед запуском (`store.ts:559-589`).
3. `flush` проходит по очереди и на каждое событие делает `s = { ...s, ...applyBuildEvent(s, e) }`. Для `output` и `step` дальше вызывается `withOutput` (`store.ts:225-228`), а он вызывает `appendOutput` (`src/features/build/model.ts:30-41`). Здесь расходится стоимость с ожиданием: `appendOutput` на каждое событие делает `lines.concat(...)`, то есть копирует весь массив строк консоли, а когда в консоли больше `MAX_CONSOLE_LINES = 20_000` строк (`model.ts:17`), ещё и `slice(...)`, вторую копию. Для `message` событие делает `[...s.messages, e.message]` (`store.ts:240`) и копирует весь список сообщений.
4. Опубликовать нужно только последний массив (`useBuildRun.setState(s)`), остальные K-1 копий сразу уходят в мусор. Если за 16 мс пришло K строк, а в консоли N строк, один `flush` копирует порядка K × N элементов вместо K. Болтливая сборка Gradle, Maven, MSBuild или cargo быстро доходит до 20 000 строк, и дальше каждый кадр делает K полных копий на UI-потоке, как раз когда пользователь смотрит на консоль и прокручивает её. Сборка с тысячами предупреждений копирует `messages` квадратично по их числу.

Где именно проблема: `flush` применяет события по одному, и `appendOutput` копирует весь буфер на каждое из них, а не один раз на пачку.

## Что меняем

- В обоих `flush` сначала собираем новые строки всех `output` и `step` из пачки (с их `kind` и `cwd`) и вызываем `appendOutput` один раз на пачку: один `concat` и не больше одного `slice`. Счётчик `dropped` считаем один раз для пачки.
- Все `message` из пачки добавляем одним `concat`.
- Остальные виды событий (`started`, `progress`) и порядок применения оставляем как есть. `applyBuildEvent` остаётся чистой функцией для одиночного события, её используют тесты.
- Кольцевой буфер для консоли не делаем: это отдельная и более крупная правка, вернёмся к ней, если замер покажет, что одной копии на кадр мало.

## Не меняется

- Содержимое консоли: те же строки, в том же порядке, с теми же `kind` и `cwd`, тот же лимит в 20 000 строк и тот же `dropped`.
- Условие `!finished` в первом `flush`: после завершения сборки принимаем только `output` и `step`.
- Частота обновления (16 мс) и бэкенд: события по-прежнему идут по одной строке.

## Критерий проверки

- Юнит-тест рядом с `src/features/build/build.test.tsx`: прогоняем одну и ту же пачку событий (смесь `step`, `output` со stderr и без, `message`, начиная с консоли из 19 990 строк, чтобы сработал лимит) через старое поэлементное применение и через новый пакетный путь. Итоговые `lines`, `dropped`, `messages` и `stepCwd` совпадают.
- Замер: vitest `bench` для `flush` с 20 000 строк в консоли и пачкой из 500 однострочных событий, до и после. Чисел пока нет, не измеряли.
- По желанию `pnpm perf` со сценарием, который льёт большой лог сборки: число long task до и после. Такого сценария сейчас, навскидку, нет.

## Открытые вопросы

- Как часто в реальных сборках в одну пачку попадают сотни строк, мы не проверяли. Выигрыш на типичной сборке может быть небольшим, на шумной (Gradle с `--info`, cargo с кучей предупреждений) заметным.
- Нужен ли тот же приём для `BuildView` (рендер списка строк), мы не смотрели.

## Текст для GitHub issue

Title: Build tool window copies the whole console buffer for every streamed output line

**Summary**

While a build streams output, the Build tool window applies queued events one at a time, and each `output` event copies the entire console array (up to 20,000 lines). One 16 ms flush therefore costs O(events in batch × console size) array copies on the UI thread instead of O(events in batch). Found by static review; not reproduced or measured in the running app.

**Mechanism**

1. The backend sends one `BuildEvent::Output` per line of process output (`crates/ide-build/src/compile/mod.rs:1019-1025`; also `mod.rs:978`, `structure.rs:1107`), and one `BuildEvent::Message` per diagnostic (`mod.rs:1014`).
2. The frontend queues events and flushes every 16 ms (`src/features/build/store.ts:433-451`; the launch-build path has its own `flush` at `store.ts:559-589`).
3. `flush` loops over the batch: `s = { ...s, ...applyBuildEvent(s, e) }`. For `output`/`step` this goes through `withOutput` (`store.ts:225-228`) into `appendOutput` (`src/features/build/model.ts:30-41`), which does `lines.concat(...)` (full copy) and, past `MAX_CONSOLE_LINES = 20_000`, `slice(...)` (second full copy). For `message` it does `[...s.messages, e.message]` (`store.ts:240`).
4. Only the final state is published (`useBuildRun.setState(s)`); the K-1 intermediate arrays are garbage. With a console at the 20k cap and hundreds of lines per frame, each frame does hundreds of 20k-element copies. Builds with thousands of warnings copy `messages` quadratically.

**Expected vs actual**

- Expected: one append (one `concat`, at most one trim) per flush, so the cost per frame is proportional to the new lines.
- Actual: one full copy (two once the cap is reached) per event.

**Proposed fix**

- In both `flush` functions, collect the lines of all queued `output`/`step` events (with their `kind`/`cwd`) and call `appendOutput` once per batch; compute `dropped` once.
- Append all queued `message` events with one `concat`.
- Keep `applyBuildEvent` for single events and leave other event kinds, ordering and the `!finished` filter unchanged.
- A ring buffer for the console is out of scope unless measurements show it is still needed.

**How to verify**

- Unit test: feed the same mixed batch (starting from 19,990 existing lines so the cap triggers) through the old per-event path and the new batched path; `lines`, `dropped`, `messages` and `stepCwd` must be identical.
- Benchmark: vitest `bench` of `flush` with 20,000 existing lines and 500 one-line events, before/after. Not measured yet; no numbers are claimed here.

## Решение

- Решение: берём
- Приоритет: P1, сложность S
- Что поправить в proposal перед apply: нет. Делать общий пакетный обработчик с одним проходом и последовательным обновлением started, stepCwd, progress; сохранить порядок, stderr, многострочные события, dropped, фильтрацию после завершения и различия двух путей сборки. withOutput сейчас дважды разбирает текст на строки, учесть. Сравнить итоговое состояние с поэлементным обработчиком, включая несколько started и step в пачке.
- Порядок и зависимости: полностью независим в группе, можно параллельно и брать рано. Файлы: src/features/build/{store.ts,model.ts,build.test.tsx}.
- Не проверено: реальная частота больших пачек и вклад рендера.
