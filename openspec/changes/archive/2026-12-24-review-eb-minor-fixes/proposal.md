## Проблема

Пакет мелких находок из `src/editor` (после сверки остались две, обе про навигацию). Все нашли статическим чтением, ничего не запускали и не измеряли. У каждого пункта свой короткий разбор и свой блок для issue; в PR можно брать пункты по одному или группой.

### 4. Упавший провайдер навигации блокирует все следующие

1. `contributedNavigation` (`navigationProviders.ts`, около 62-70) идёт по `providers` по порядку с `await provider(view, offset)` без try/catch.
2. Если провайдер N бросает, цикл выходит с ошибкой. Проблемный шаг: провайдеры после N для этого offset не спрашиваются. Запись в `pending` удаляется, следующий hover снова спрашивает N, снова падение. Оба вызывающих в `lsp/navigation.ts` ловят ошибку через `.catch(() => null)`, поэтому пользователь видит просто отсутствие перехода. Провайдеров больше десятка (`features/django`, `jinja`, `rails`, `aspnet`, `plugins` и другие), и провайдер плагинов делает `call(...)` без обработки ошибки.
3. `pending` ключуется точным offset, поэтому мышь над словом спрашивает каждого провайдера по разу на каждый символ, пока попадание (`hits`) не накроет слово.

В `relatedItems` (`relatedProviders.ts`) падения провайдеров уже ловятся через `.catch`. Где именно проблема: нет обработки ошибки одного провайдера в цикле.

### 5. Next/Previous Method и Super Method используют каретку и outline до запроса

1. `caretOutline` (`navigation/index.ts`, около 57-70) ждёт синхронизации, читает каретку, потом ждёт `docOutline`.
2. За это время пользователь печатает. `gotoMethod` переводит позицию из старого outline через `posToOffset(view.state.doc, target)` уже по новому документу. Проблемный шаг: каретка попадает не туда, если правка выше неё, и `scrollIntoView` двигает окно.
3. В `superMethod` (около 104-142) `head` читается до четырёх `await`, а `caretAnchor(view, head)` после них. Вкладка за это время может закрыться, и `view` уничтожен. Если каретка сдвинулась, якорь попапа указывает не на ту позицию.

Другие потоки (`signature.ts`, `hierarchy.ts`) сверяют `view.state.doc !== state.doc`, эти нет. Где именно проблема: нет сравнения документа до и после запроса.

## Что меняем

- Пункт 4: каждый провайдер в try/catch, при ошибке пропускаем; отмену пробрасываем при необходимости. Offset нормализовать к началу слова для ключа `pending` — по желанию.
- Пункт 5: запоминаем `view.state.doc` до запроса и выходим, если он изменился (или мапим цель через изменения); перед попапом проверяем `view.dom.isConnected`.

## Не меняется

- Порядок провайдеров и результат, когда никто не падает.
- Поведение Next/Previous Method и Super Method, если документ за время запроса не менялся.
- IPC-типы и `src/bindings.ts`.

## Критерий проверки

- Пункт 4: тест с провайдером, который бросает, и вторым, который отвечает; ждём ответ второго. Тест падает до фикса.
- Пункт 5: нажать Next Method и быстро печатать на медленном сервере. Не проверяли.

## Открытые вопросы

- Как часто провайдеры падают на практике, не проверяли.

## Снято при сверке 2026-12-22

Сверяли с upstream/main 87f5a2882 чтением кода, ничего не запускали. Номера оставшихся пунктов прежние.

- Пункт 1 (запрос после отменённого запуска): не стоит делать. Второй запуск должен попасть в ожидание `whenSynced`, это время одной отправки правок. Лишний ответ и так отбрасывается по `run.signal.aborted`.
- Пункт 2 (`memo` иконок рекурсии и лямбд): отдельно не берём. Сброс от правки другого документа задуман (`watchOtherFiles`: имена могут разрешиться иначе). Лишний сброс от сохранения своего же файла перенесли в `review-eb-inheritance-cache-bump`, причина там общая.
- Пункт 3 (пересборка маркеров на нажатие): не стоит делать. Несколько сотен лёгких объектов на нажатие, замера нет.
- Пункт 6 (TextField и каретка): сценарий не нашли. `CommitView.tsx` и `CommentEditor.tsx` хранят значение синхронно и без преобразования, эффект выходит по `doc.eq(text)`. Остальных родителей не проверяли.
- Пункт 7 (`withFallback` с `"slow"`): мёртвый путь. `git grep` по `src` находит `"slow"` только в `structure/index.ts` и его тесте.

## Решение

- Оба пункта живые, польза низкая, P3, сложность S. Делаем отдельными PR.
- Общих файлов с другими change нет: пункт 4 правит `navigationProviders.ts`, пункт 5 `navigation/index.ts`.

## Текст для GitHub issue

Ниже по блоку на каждый пункт. Все блоки основаны на статическом чтении кода, ни один не воспроизведён.

### Issue 4

Title: A failing navigation provider blocks all providers after it

Summary

`contributedNavigation` awaits providers one by one without error handling; one rejecting provider hides all later providers for that offset. Reading confirms the missing handling; the user-visible effect depends on which providers are registered.

Steps / mechanism

1. `src/editor/navigationProviders.ts:~62-70` loops over `providers` with `await provider(view, offset)` and no try/catch.
2. If provider N rejects, providers after N are never asked; the pending entry is deleted, so the next hover repeats the failure.
3. `pending` is keyed by exact offset, so moving across a word asks every provider once per character offset until a hit covers the word.

Expected vs actual

- Expected: a failing provider is skipped, as `relatedItems` does with `.catch`.
- Actual: the loop exits with the error.

Proposed fix

Wrap each provider in try/catch and skip on error; optionally key `pending` by word start.

How to verify

Register a provider that throws plus a second one that answers; the second must answer. Test fails before the fix. Not run yet.

### Issue 5

Title: Next/Previous Method and Super Method use a caret and outline captured before the request

Summary

The caret and outline are read before awaits; after an edit the old position is applied to the new document. Suspected, not reproduced.

Steps / mechanism

1. `caretOutline` (`src/editor/navigation/index.ts:~57-70`) waits for sync, reads the caret, then awaits `docOutline`.
2. The user types; `gotoMethod` applies the old target with `posToOffset(view.state.doc, target)` to the new document and moves the caret and viewport.
3. `superMethod` (~104-142) reads `head` before four awaits and uses `caretAnchor(view, head)` after them; the view may be gone or the caret may have moved.

Expected vs actual

- Expected: the action is dropped, or the target is mapped, when the document changed (as `signature.ts` and `hierarchy.ts` do with `view.state.doc !== state.doc`).
- Actual: the caret can land in the wrong place.

Proposed fix

Remember `view.state.doc` before the request and return when it changed; check `view.dom.isConnected` before opening the popup.

How to verify

Press Next Method and type quickly on a slow server. Not run.

## Итог

Дата: 2026-12-24. Код читали на upstream/main 0fa5739f7, ничего не собирали и не запускали.

Вердикт: не делаем.

Причина: оба оставшихся пункта редкие, случаев на практике не видели. Текст не теряется: в пункте 5 может сместиться только каретка.

Что осталось реальным, но не стоит PR:

- Пункт 4: ошибка одного провайдера навигации скрывает следующих.
- Пункт 5: Next Method после правки во время запроса может попасть не на ту строку.
