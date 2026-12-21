# Убрать квадратичную работу и полный ререндер на каждый кусок вывода Python Console

Тип — производительность. Нашли при статическом ревью `main`. Путь в коде подтверждён, подтормаживание не измеряли.

## Проблема

1. Пользователь запускает в консоли цикл с печатью, например `for i in range(10**6): print(i)`. Хост запуска присылает много кусков `stdout` в `channel.onmessage` (`src/features/python-console/store.ts:145-155`).
2. На каждый кусок `append()` вызывает `appendSpans(output, spans)` (`store.ts:56-58`). Та копирует весь массив спанов и склеивает спаны одного стиля через `prev.text + span.text` (`src/ui/ansi.ts:152-160`). Обычный вывод превращается в один спан, который всё растёт.
3. `tail()` идёт по спанам с конца (`store.ts:47-54`). Когда вывод больше `MAX_CHARS` (1 000 000), на каждом куске она режет головной спан, то есть копирует строку до 1 МБ.
4. `useConsole.setState` вызывается на каждый кусок, без пачек по кадру. `ConsoleView` подписан на весь стор (`useConsole()` без селектора, `src/features/python-console/ConsoleView.tsx:12`), перерисовывается, React переписывает текст большого спана (`ConsoleView.tsx:73-78`). Браузер заново раскладывает до 1 МБ текста, а layout-эффект синхронно читает `scrollHeight` (`ConsoleView.tsx:19-22`).
5. Здесь расходится: стоимость одного куска растёт вместе с объёмом вывода, а кусков много, поэтому UI-поток подвисает, пока скрипт активно печатает.

Где именно проблема: каждый кусок вывода без буферизации копирует и перерисовывает весь накопленный вывод.

## Что меняем

- Копим куски и сбрасываем их в стор раз в `requestAnimationFrame`. Так уже делает лог-редактор плагинов (`frame ||= requestAnimationFrame(flush)`).
- Храним вывод списком строк или блоков с ограничением размера и обрезаем целыми блоками, а не режем один большой спан. Дальше — виртуализированный список, о котором уже есть заметка у `MAX_CHARS` (`store.ts:38`).
- В `ConsoleView` берём поля стора селекторами, чтобы смена `status`, `history` или `variables` не перерисовывала вывод.

## Не меняется

- Лимит в 1 000 000 символов (смысл «последний миллион символов»), цвета ANSI, stderr красным.
- Протокол запуска консоли и разбор служебных сообщений драйвера.

## Критерий проверки

- Юнит-тест: N кусков за один кадр дают один `setState`.
- `pnpm perf` со сценарием, который печатает 200 тысяч строк в консоль: сравнить число long tasks и время кадра до и после. Не измеряли.

## Открытые вопросы

- Делаем сразу виртуализацию или сначала только батчинг и блоки? Предлагаем начать с батчинга, он даёт основной выигрыш малой правкой.

## Текст для GitHub issue

Title: Python Console output does O(total output) work and a full re-render for every stdout chunk

**Summary**

Each stdout chunk in the Python Console copies the span array, grows one merged string, may slice up to 1 MB, and triggers a store update and a full re-render of the output. Cost per chunk grows with total output, so a script that prints heavily stalls the UI thread. Found by static review of `main`; the code path is confirmed, lag was not measured.

**Mechanism**

1. A script prints in a loop; many `stdout` chunks arrive at `channel.onmessage` (`src/features/python-console/store.ts:145-155`).
2. For each chunk `append()` calls `appendSpans` (`store.ts:56-58`), which copies the array and merges same-style spans via string concatenation (`src/ui/ansi.ts:152-160`), so plain output becomes one growing span.
3. Past `MAX_CHARS` (1,000,000), `tail()` (`store.ts:47-54`) slices the head span on every chunk, copying up to 1 MB.
4. `useConsole.setState` fires per chunk; `ConsoleView` subscribes to the whole store (`ConsoleView.tsx:12`), re-renders the spans (`ConsoleView.tsx:73-78`) and reads `scrollHeight` in a layout effect (`ConsoleView.tsx:19-22`).
5. Per-chunk cost grows with output size.

**Expected vs actual**

- Expected: heavy output is batched per frame and costs roughly proportional to new text.
- Actual: every chunk copies and re-renders the whole accumulated output.

**Proposed fix**

- Buffer chunks and flush once per `requestAnimationFrame` (as the plugin log editor does).
- Store output as capped lines/blocks and trim whole blocks; later, a virtualised list (see the note at `store.ts:38`).
- Use selectors in `ConsoleView` so other state changes don't re-render the output.

**How to verify**

- Unit test: N chunks within one frame produce one `setState`.
- `pnpm perf` scenario printing 200k lines; compare long tasks and frame time before/after. Not measured yet.

## Решение

- Решение: берём с поправкой
- Приоритет: P1, сложность M
- Что поправить в proposal перед apply: подтверждены обновление стора на каждый непустой фрагмент, копирование массива в `appendSpans`, объединение строк, обрезка `tail`, подписка всего `ConsoleView`. Квадратичное копирование строк и полную переразметку DOM на каждый фрагмент из кода вывести нельзя: один спан даёт массив длины один, лимит задан в миллионе единиц UTF-16, не в байтах. Сначала ограниченная очередь с пакетной публикацией, блоки только если станет ясно, что нужны. Сохранить точный хвост, порядок stdout/stderr/echo, завершение, Clear, restart, смену проекта; предусмотреть ограничение памяти при приостановленном `requestAnimationFrame`. Вынести вывод в компонент со своей подпиской, виртуализацию отложить до замеров. Общий `src/ui/ansi.ts` не менять.
- Порядок и зависимости: независимо, можно параллельно. Общие файлы: `src/features/python-console/{store.ts,ConsoleView.tsx}`. Похожая задача в review-x-build-console-batch-append (`build/store.ts`, `build/model.ts`): параллельно можно.
- Не проверено: реальная квадратичность, длительность кадров, зависание окна.
