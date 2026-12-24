# Каждый LSP-запрос ждёт синхронизации всех открытых редакторов

Находка статического ревью `src/editor` (13a-6). Код читали; может ли синхронизация застрять, не проверяли (`core/sync/DocSync.ts` вне объёма ревью, читали только `whenIdle`).

## Проблема

1. Любая функция редактора, которой нужен язык (подсказки типов, семантические токены, линзы, лампочка, автодополнение), зовёт `lspRequest` (`src/editor/lsp/lsp.ts:96-105`).
2. `lspRequest` перед отправкой ждёт `whenAllSynced()` (`src/editor/api.ts:433-438`). Это `Promise.all` по `whenSynced` всех зарегистрированных редакторов и по отложенным правкам ячеек ноутбуков.
3. `whenSynced` вызывает `model.sync.whenIdle()` (`src/editor/core/sync/DocSync.ts:161`): ждёт, пока завершится текущая попытка отправки правок в бэкенд, включая восстановимые сбои.
4. Проблемный шаг: если у одного редактора синхронизация медленная или не завершается (бэкенд занят, потерялось событие, скрытая вкладка с накопленными правками, ячейка ноутбука), все остальные редакторы ждут вместе с ним, в том числе активный.
5. Проверка `wanted()` стоит после ожидания, поэтому отменённые запросы копятся и уходят пачкой, когда ожидание закончилось.

Где именно проблема: запросу по одному документу нужно ждать его самого, а ждёт он все открытые документы.

## Что меняем

- Для запросов по одному документу ждём только синхронизации этого документа.
- Запросам по всему проекту (ссылки, переименование, поиск использований) ждать все редакторы по-прежнему нужно: сервер отвечает по копии бэкенда. Для них оставляем ожидание, но с таймаутом, после которого запрос уходит.
- Проверку `wanted()` делаем до ожидания тоже, чтобы отменённые запросы не копились.

## Не меняется

- Гарантия, что правки, набранные прямо перед командой (например, переход к определению сразу после набора), доходят до сервера раньше запроса.
- Протокол синхронизации `DocSync`, события бэкенда.
- Тексты ошибок и поведение при недоступном сервере.

## Критерий проверки

- Тест: один редактор с `documentSynced`, который не завершается; запрос по другому документу выполняется.
- Тест: запрос по проекту после таймаута уходит.
- Вручную не воспроизводили: сломанную синхронизацию в живом приложении не наблюдали, не проверяли.

## Открытые вопросы

- Бывает ли на практике, что `whenIdle` не завершается: не проверяли. Если нет, остаётся только лишнее ожидание на здоровых редакторах, и приоритет падает до P3.
- Какие вызовы `lspRequest` по смыслу проектные, а какие по одному документу: не разобрали. Список нужен до реализации.
- Какое значение таймаута взять: решаем с мейнтейнерами.

## Решение

- Берём. Приоритет P2, сложность M (оценка).
- Зависимости: нет. Общие файлы: `src/editor/lsp/lsp.ts`, `src/editor/api.ts`; много потребителей `lspRequest`, нужен прогон всего набора тестов `src/editor`.

## Текст для GitHub issue

Title: Every LSP request waits for all open editors to sync

Summary

`lspRequest` awaits `whenAllSynced()`, so one editor with a slow or stuck sync delays language features in every other editor, including completion. Found by reading the code; whether a sync can get stuck was not verified and the problem is not reproduced.

Mechanism

1. Background features (inlay hints, semantic tokens, code lens, bulb, completion) call `lspRequest` (`src/editor/lsp/lsp.ts:96-105`).
2. It awaits `whenAllSynced()` (`src/editor/api.ts:433-438`): `Promise.all` over `whenSynced` of every registered editor and every pending notebook edit.
3. `whenSynced` resolves through `model.sync.whenIdle()` (`src/editor/core/sync/DocSync.ts:161`).
4. The `wanted()` check runs only after that wait (`lsp.ts`), so superseded requests pile up behind it and all fire together.

Expected vs actual

- Expected: a request about one document waits for that document only. Project-wide requests (references, rename) wait for pending edits but give up waiting after a timeout.
- Actual: one slow or never-settling editor holds language features in all other editors.

Proposed fix

Wait only for the requesting document for single-document requests; keep the global wait with a timeout for project-wide ones; check `wanted()` before the wait as well.

How to verify

Unit test with one editor whose `documentSynced` never resolves and a request for another document. Not reproduced in the running app; no measurements.

## Итог

2026-12-22. Не стоит делать. Сверяли с upstream/main 87f5a2882 чтением кода.

- Ожидание всех редакторов нужно и запросу по одному документу: автодополнение и типы в файле A зависят от несохранённых правок в файле B. Если ждать только A, сервер ответит по старому тексту B.
- Лишнего ожидания почти нет. `DocSync.whenIdle` (`src/editor/core/sync/DocSync.ts`) сам отправляет буфер и сразу завершается, если документ синхронизирован, закрыт или на паузе из-за потери связи. Обычно правки есть только в активном документе.
- Навсегда ожидание зависнет, только если бэкенд не ответит на правку вообще. Такого случая не нашли, а таймаут скрыл бы его ценой ответов по старому тексту.
