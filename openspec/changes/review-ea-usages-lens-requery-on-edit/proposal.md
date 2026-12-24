# Линзы использований после каждой правки заново спрашивают сервер про все объявления на экране

Находка статического ревью `src/editor` (13a-3). Код читали; стоимость запросов на сервере не измеряли.

## Проблема

1. Пользователь печатает символ. `UsagesLensPlugin.update` видит `docChanged` и зовёт `refresh()`: отменяет текущие запросы и ставит `schedule` на 900 мс (`src/editor/lsp/codeLens.ts:386-392`, `:279`).
2. Через 900 мс `run` сравнивает `this.cacheDoc !== text`. Объект `Text` после любой правки новый, поэтому `cache`, `incomplete` и `retries` заменяются пустыми (`codeLens.ts:440-446`).
3. Проблемный шаг: все объявления в окне просмотра (плюс-минус 10 строк, не больше `MAX_PER_PASS = 40`) считаются непосчитанными. На каждое уходит `commands.lspReferences` по всему проекту, а для переопределённых методов ещё `overriddenMethods` и `overriddenReferences`. Запросы идут по 4 штуки (`CONCURRENCY`).
4. Во втором видимом редакторе то же происходит от правки в другом документе: `onEditorEvent` вызывает `invalidate()` (`codeLens.ts:330-336`).
5. Пользователь видит на экране старые числа (показанные линзы держатся через `stale`), поэтому сбоя не заметно. Заметна нагрузка: каждая пауза в наборе текста до 40 поисков ссылок на том же языковом сервере, который отвечает за автодополнение и диагностики. Запросы переднего плана их отменяют, но после паузы проход начинается заново.

Где именно проблема: кеш счётчиков привязан к идентичности объекта `Text`, поэтому любая правка, даже не затрагивающая объявления, сбрасывает все счётчики.

## Что меняем

- Сохраняем счётчики между правками, если правка не задела их объявление: переносим ключ (`line:col:name`) через `ChangeSet` и держим старое число до настоящего сигнала инвалидации (`invalidate()` по событиям проекта, `onServerSettled`).
- Либо обновляем счётчики не на каждой паузе, а при сохранении или после более длинной тишины, и не запускаем проход, пока пользователь печатает.
- Какой из двух вариантов брать, решаем при реализации; второй проще, первый точнее.

## Не меняется

- Вид линз, тексты, настройки Code Vision.
- Логика отмены при запросах переднего плана, лимиты `MAX_PER_PASS` и `CONCURRENCY`, особая обработка Dart.
- Сигналы, которые честно инвалидируют счётчики (правка другого файла, `fsChanged`, `workspaceEditApplied`).

## Критерий проверки

- Лог вызовов `lspReferences` при наборе текста в файле примерно с 30 методами: до правки и после. Не измеряли.
- Тест на `UsagesLensPlugin` с подменённым `commands.lspReferences`: после правки строки, не трогающей объявления, повторных запросов нет.
- Счётчик обновляется, когда ссылки действительно изменились (правка в другом файле, сохранение).

## Открытые вопросы

- Сколько стоит один `lspReferences` на серверах Java, Rust, TypeScript: не измеряли. От этого зависит, P2 это или P3.
- Устраивает ли пользователей, что число может отставать после правки в этом же файле до сохранения: вопрос мейнтейнерам (поведение Code Vision), по умолчанию без изменения видимого поведения не делаем.

## Решение

- Берём с поправкой: в отчёте сказано, что линзы теряются, но на экране они остаются, так что дело в нагрузке, а не в мерцании. Приоритет P2, сложность M (оценка).
- Зависимости: нет. Общие файлы: `src/editor/lsp/codeLens.ts`.

## Сверка 2026-12-22

Сверяли с upstream/main 87f5a2882 чтением кода, ничего не запускали.

- Живой: `run` в `codeLens.ts` по-прежнему сбрасывает `cache`, когда `cacheDoc !== text`. Польза между низкой и средней, зависит от цены `lspReferences`, а её не измеряли.
- Запросы линз отменяют только вызовы через `lsp/foreground.ts`: переход к объявлению, меню намерений, Refactor This, Find Usages. Автодополнения среди них нет, оно делит сервер с линзами.
- Нужны замер и решение мейнтейнера: ссылки внутри этого же файла после правки могут измениться, а перенос счётчиков оставит старое число. До замера в работу не берём.

## Текст для GitHub issue

Title: Usages code lens re-requests references for every visible declaration after each edit

Summary

After every edit the usages code lens drops its whole count cache and asks the language server for references of up to 40 declarations in the viewport again. This was found by reading the code; the server cost has not been measured and the problem is not reproduced.

Mechanism

1. `UsagesLensPlugin.update` calls `refresh()` on `docChanged` (`src/editor/lsp/codeLens.ts:386-392`), which cancels pending requests and schedules `run` after 900 ms (`:279`).
2. `run` finds `this.cacheDoc !== text` (a new `Text` object after any edit) and resets `cache`, `incomplete` and `retries` (`:440-446`).
3. Every declaration in the viewport (plus or minus `MARGIN_LINES`, at most `MAX_PER_PASS = 40`) is queried with `commands.lspReferences`, plus `overriddenMethods` and `overriddenReferences`, four at a time.
4. An edit in another document triggers `invalidate()` in every other visible editor through `onEditorEvent` (`:330-336`).

Expected vs actual

- Expected: counts survive edits that do not touch the declaration or the files that use it.
- Actual: each typing pause can start up to 40 project-wide reference searches on the same server that serves completion and diagnostics. Foreground requests cancel them, but they restart after the next pause.

Proposed fix

Keep counts across edits by mapping keys through the change set and invalidating only on real signals, or refresh on save or after a longer idle and skip the pass while the user is typing.

How to verify

Log `lspReferences` calls while typing in a file with about 30 methods, before and after. Not measured yet. A unit test with a stubbed `lspReferences` can assert that an unrelated edit causes no new requests.
