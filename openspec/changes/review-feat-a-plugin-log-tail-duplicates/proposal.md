# Лог плагина в Run дублирует куски, если опрос дольше 1,2 с

Тип — баг. Нашли статическим ревью main, в приложении не воспроизводили.

## Проблема

1. Пользователь запускает конфигурацию плагина, во вкладке лога монтируется `PluginLogTailPane` с `running = true` (`src/features/run/RunView.tsx:765-797`). Эффект сразу вызывает `poll()` и заводит `setInterval(poll, 1200)` (строка 793).
2. Опрос A читает `offsetRef.current`, допустим 0, и ждёт `pluginRunLogTail(pluginId, path, 0)` (строка 770).
3. Ответ идёт дольше 1,2 с: удалённое окно по SSH или P2P, медленный диск, большой кусок. Таймер запускает опрос B. Он тоже читает `offsetRef.current === 0`, потому что A ещё не сохранил новое смещение.
4. A получает ответ, дописывает `content[0..N]` в `ConsoleModel` и ставит `offsetRef = N` (строка 774).
5. B получает те же байты с нуля и дописывает их ещё раз. Здесь расходится: в консоли один и тот же блок дважды. Пока задержка держится, это повторяется на каждом тике.

Хвост лога Tomcat (`src/features/run/tomcatSession.ts:514-515`, флаг `buf.polling`) и live watches отладчика (`src/features/debugger/js/liveWatches.ts:52-53`) от параллельных опросов защищены, хвост лога плагина — нет.

Где именно проблема: в `PluginLogTailPane` следующий опрос стартует, не дожидаясь предыдущего, и оба читают одно смещение.

## Что меняем

- Не запускаем опрос, пока идёт предыдущий: флаг `inFlight` в ref, как `buf.polling` у Tomcat. Либо меняем `setInterval` на `setTimeout`, который взводим заново после завершения опроса.
- Дополнительно отбрасываем ответ, если смещение, с которым его запрашивали, уже не равно `offsetRef.current`.

## Не меняется

- Частота опроса (1,2 с), команда `plugin_run_log_tail` и её контракт.
- Поведение при `truncated` (консоль очищается) и при отсутствии файла.

## Критерий проверки

- Vitest на `PluginLogTailPane` с fake timers: мок `pluginRunLogTail` отвечает через 2 с одним и тем же содержимым для смещения 0. Ждём, что содержимое в модели один раз. На текущем коде тест падает (тест пока не написан, не запускали).

## Открытые вопросы

- Как часто это случается у пользователей, не знаем: задержку не замеряли, в приложении не воспроизводили.

## Текст для GitHub issue

Title: Run: plugin log tail appends the same chunk twice when a poll takes longer than 1.2 s

**Summary**

`PluginLogTailPane` polls `plugin_run_log_tail` with `setInterval(…, 1200)` and has no in-flight guard. When one call takes longer than the interval, the next poll reads the same offset and the same bytes are appended to the console twice. Found by code reading; not reproduced in the running app.

**Mechanism**

1. `PluginLogTailPane` mounts with `running = true`; the effect calls `poll()` and starts `setInterval(poll, 1200)` (`src/features/run/RunView.tsx:793`).
2. Poll A reads `offsetRef.current` (0) and awaits `pluginRunLogTail(pluginId, path, 0)` (`RunView.tsx:770`).
3. The call takes more than 1.2 s (remote window over SSH/P2P, slow disk, large chunk). The interval fires poll B, which also reads offset 0.
4. A resolves, appends `content[0..N]` to the `ConsoleModel` and sets `offsetRef = N` (`RunView.tsx:774`).
5. B resolves with the same bytes and appends them again. Under sustained latency this repeats on every tick.

The Tomcat log tail (`src/features/run/tomcatSession.ts:514-515`, `buf.polling`) and debugger live watches (`src/features/debugger/js/liveWatches.ts:52-53`) already guard against overlapping polls.

**Expected vs actual**

- Expected: each byte of the plugin log appears once.
- Actual: when a poll is slower than 1.2 s, the same block is appended twice.

**Proposed fix**

Skip a tick while a poll is in flight (an `inFlight` ref, like `buf.polling`), or replace `setInterval` with a `setTimeout` re-armed after each poll. Optionally drop a response whose request offset no longer equals `offsetRef.current`.

**How to verify**

A vitest for `PluginLogTailPane` with fake timers and a mocked `pluginRunLogTail` that resolves after 2 s with the same content for offset 0: the model must contain the content once. Expected to fail on current code (test not written yet, not run). Real-world latency was not measured.

## Решение

- Решение: берём
- Приоритет: P2, сложность S
- Что поправить в proposal перед apply: фактическое имя компонента `PluginLogTailPane` (`src/features/run/RunView.tsx:765–797`). Флаг `inFlight` делать локальным для экземпляра эффекта с очисткой в `finally`; общий ref между поколениями эффекта может заблокировать финальное чтение. Сохранить `cancelled`, немедленный финальный опрос при `running=false`, обработку truncation. Добавить компонентный тест.
- Порядок и зависимости: независимо, можно параллельно. Не объединять с review-feat-b-plugin-output-full-replace (другая реализация вывода, `plugins/views/outputStore.ts`). Миграцию консольных контрактов Run (из review-feat-a-cross-feature-imports) проводить после этого исправления, импорты `RunView.tsx` сохранять.
- Не проверено: распространённость медленных ответов.

## Сверка 2026-12-22

Сверяли с upstream/main 87f5a2882 чтением кода, ничего не запускали. Проблема на месте. Если этот раздел расходится с текстом выше, верен он.

- Компонент называется `PluginLogTailPane`, опрос — `src/features/run/RunView.tsx:828-867`, вызов `pluginRunLogTail` — строка 834.
- Смена `running` дублей не даёт: у прежнего эффекта `cancelled = true`, его ответ отбрасывается. Дубли появляются только внутри одного эффекта, когда ответ идёт дольше 1,2 с.
- Польза низкая: нужны плагин, который отдаёт `logFiles`, и медленный хост.
