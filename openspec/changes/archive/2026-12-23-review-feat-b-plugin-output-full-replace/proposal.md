# Не перерисовывать все вкладки вывода плагинов при записи в один канал

Тип — фикс, спека молчала: пользователь теряет выделение в выводе плагина. Попутно уходит лишняя работа. Нашли при статическом ревью `main`. Путь в коде подтверждён, стоимость кадра не измеряли.

## Проблема

1. Плагин пишет в свой канал вывода. Хост присылает событие `outputChanged` с полным (ограниченным по размеру) текстом канала. `runtimeUi.tsx` вызывает `setPluginOutput(pluginId, channel, text)` (`src/features/plugins/runtimeUi.tsx:988-989`).
2. `setPluginOutput` копирует Map `channels` и записывает новое состояние стора (`src/features/plugins/views/outputStore.ts:6-13`).
3. Каждая открытая вкладка вывода плагина подписана через `usePluginOutput.subscribe(update)` без селектора и без сравнения (`src/features/plugins/views/logEditor.tsx:342-351`). Поэтому `update()` срабатывает во всех вкладках, в том числе тех, что показывают другой плагин или другой канал.
4. Здесь расходится: `update()` всегда делает `dispatch` с `changes: { from: 0, to: doc.length, insert: text }`, даже если текст этой вкладки не изменился. CodeMirror заменяет весь документ: заново подсвечивает, перекладывает видимую область, а выделение пользователя схлопывается. Потом вкладка прокручивается вниз, если была «прилипшей».
5. При N открытых вкладках вывода и одном болтливом плагине каждая запись стоит N полных замен документа размером до лимита канала. Пользователь выделяет или ищет текст во вкладке A и теряет выделение, когда пишет плагин B.

Где именно проблема: подписка в `logEditor.tsx` реагирует на любой канал и заменяет документ целиком, а не дописывает разницу.

## Что меняем

- В `update()` берём текст своего канала и выходим, если он совпадает с прошлым значением. Или подписываемся с селектором на `channels.get(key)`.
- Если новый текст продолжает старый, отправляем только добавленный хвост, а если лимит обрезал начало — удаление в начале. Так уже делает `append()` для PTY-логов в том же файле.

## Не меняется

- Протокол `outputChanged` и `revealOutput`, лимит канала на стороне хоста.
- Поведение PTY-вкладок и «прилипание» к низу.

## Вне объёма

- Протокол хоста: он по-прежнему присылает канал целиком.
- Кнопка Clear: следующая запись плагина возвращает весь канал, как сейчас.
- Кнопка Scroll to End и прочие новые элементы вкладки.

## Критерий проверки

- Юнит-тест: две вкладки вывода на разные каналы. Вызываем `setPluginOutput` для канала B и проверяем, что вкладка A не получила транзакцию.
- Тест на дописывание: новый текст продолжает старый, проверяем, что выделение пользователя в старой части сохранилось.
- Замер `pnpm perf` или трассировка с плагином, пишущим 10 раз в секунду при двух открытых вкладках, — не измеряли, делаем при реализации.

## Открытые вопросы

- Как часто реальные плагины пишут в канал и насколько велик лимит — не проверяли.

## Текст для GitHub issue

Title: Every plugin output update replaces the whole text of every open plugin output tab

**Summary**

Plugin output tabs subscribe to the whole output store without a selector, and each update replaces the entire CodeMirror document. One plugin writing to one channel therefore rewrites every open output tab, including tabs for other plugins, and drops the user's selection there. Found by static review of `main`; the code path is confirmed, frame cost was not measured.

**Mechanism**

1. A plugin writes to its output channel. The host sends `outputChanged` with the channel's full bounded text; `src/features/plugins/runtimeUi.tsx:988-989` calls `setPluginOutput`.
2. `setPluginOutput` copies the `channels` Map and sets new store state (`src/features/plugins/views/outputStore.ts:6-13`).
3. Every mounted output tab subscribed with `usePluginOutput.subscribe(update)`, no selector, no comparison (`src/features/plugins/views/logEditor.tsx:342-351`), so every tab's `update()` runs.
4. `update()` dispatches `{ from: 0, to: doc.length, insert: text }` unconditionally: full re-highlight and layout, selection collapses, then scroll-to-bottom if sticky.
5. With N output tabs and one chatty plugin, each write costs N full-document replacements.

**Expected vs actual**

- Expected: only the tab showing the changed channel updates, and only by the appended text.
- Actual: all output tabs replace their whole document on every write to any channel.

**Proposed fix**

- In `update()`, return early when this tab's channel text is unchanged (or subscribe with a selector on `channels.get(key)`).
- When the new text extends the old one, dispatch only the appended suffix (plus a head deletion when the bound trimmed it), as `append()` in the same file already does for PTY logs.

**How to verify**

- Unit test: two output tabs, `setPluginOutput` for channel B, assert tab A's view received no transaction.
- Performance: `pnpm perf` or a trace with a plugin logging at 10 Hz and two output tabs open. Not measured yet.

## Решение

- Решение: берём с поправкой
- Приоритет: P2, сложность S
- Что поправить в proposal перед apply: начать со сравнения текста канала и добавления хвоста при совпадении префикса; при очистке или неоднозначном усечении безопаснее полная замена. Учесть нормализацию переводов строк CodeMirror и UTF-16. Лимит на хосте: 1 МиБ UTF-8 на канал, до 32 каналов на плагин, хост передаёт полный снимок (`crates/ide-host/src/plugins/api/mod.rs:2812–2836`).
- Порядок и зависимости: независимо, можно параллельно. Общие файлы: `src/features/plugins/views/logEditor.tsx`, опционально `outputStore.ts`, тест `src/features/plugins/__tests__/logEditor.test.tsx`. С review-feat-a-plugin-log-tail-duplicates не объединять (другая цепочка: `run/RunView.tsx`). С plugin navigation из review-feat-b-minor-fixes разные файлы.
- Не проверено: обязательная потеря выделения, стоимость подсветки, частота записей реальных плагинов.

## Сверка 2026-12-22

Сверяли с upstream/main 87f5a2882 чтением кода, ничего не запускали. Проблема на месте. Если этот раздел расходится с текстом выше, верен он.

- Подписка — `src/features/plugins/views/logEditor.tsx:342-351`, сравнения текста по-прежнему нет.
- Хост на каждую запись присылает весь канал, до 1 МиБ (`crates/ide-host/src/plugins/api/mod.rs:3356-3381`).
- Замена документа целиком сбрасывает выделение и в той вкладке, куда пишут: скопировать кусок лога, пока плагин пишет, трудно. Вывели из кода, в приложении не проверяли.
- Для логов Services мейнтейнер уже принял такой же приём, дописывание вместо замены: PR #10774.
