# Мелкие правки фронтенда по итогам ревью

Тип — пачка мелких исправлений (стабильность и производительность). Нашли при статическом ревью main, ничего не собирали, не запускали и не замеряли. Каждый пункт — отдельный issue и отдельный PR.

## Проблема

### 1. Ошибки записи в терминал копят одинаковые уведомления

1. PTY за вкладкой терминала перестаёт принимать запись (оборвалось соединение с удалённым хостом, процесс умер, а `terminalExited` ещё не пришёл). `TerminalSession.ptyId` всё ещё задан.
2. Пользователь печатает. Каждое нажатие идёт через `input()` в `write()`. `write()` отправляет одну запись за раз, нажатия во время записи склеивает в одну следующую (`src/features/terminal/session.ts:1197-1217`).
3. Каждая неудачная запись вызывает `notifications().notify({ level: "error", title: "Cannot write to terminal", … })` без `key` (`session.ts:1204-1210`). Здесь расходится: каждая ошибка добавляет новое уведомление, а не заменяет прошлое.
4. Ошибки — липкие балуны (`notificationStore.ts:116,125-128`): в истории они гаснут через 5 минут активного окна. Стек балунов и история (200 записей) забиваются одинаковыми ошибками. Вместе с проблемой из `review-ui-balloon-fade-queue` за ними прячутся все остальные балуны.

Где именно проблема: у уведомления об ошибке записи нет `key`, а запись в мёртвый PTY не прекращается. Механизм подтверждён кодом, сам сценарий с обрывом связи до `terminalExited` не воспроизводили.

### 3. Ленивый view остаётся пустым до перезагрузки окна после одной неудачной загрузки чанка

1. Окно или диалог на `lazyComponent` показывается впервые, `get()` запускает динамический импорт (`src/ui/lazy.tsx:26-57`).
2. Импорт один раз падает (сбой ввода-вывода, рестарт dev-сервера в `pnpm tauri dev`, сбой удалённого webview). `get()` сбрасывает `pending`, чтобы следующий вызов попробовал снова; компонент пишет в консоль `could not load view`.
3. Эффект зависит только от `[Component]`, а он остаётся `null`, поэтому эффект больше не запускается, пока компонент смонтирован. Здесь расходится: повторная попытка в `get()` есть, но её никто не вызывает.
4. Окна инструментов после показа остаются смонтированными, `lazyWhen` держит ребёнка смонтированным навсегда (`lazy.tsx:66-78`). Пользователь видит пустой остров без ошибки и без способа повторить.

Где именно проблема: в `LazyComponent` нет состояния ошибки и нет повода перезапустить эффект.

## Что меняем

- Пункт 1: Терминал: передаём `key: \`terminal.write.${this.key}\``в уведомление (стор заменяет уведомления с одинаковым`key`, `notificationStore.ts:305-308`). По желанию — после первой ошибки перестаём писать в этот PTY до рестарта или переподключения сессии.
- Пункт 3: Lazy: при ошибке ставим состояние ошибки и показываем маленькую заглушку с кнопкой Retry (текст через каталог `en.json` и `zh.json`), либо повторяем автоматически несколько раз с паузой, увеличивая счётчик попыток в зависимостях эффекта.

## Не меняется

- Текст и уровень уведомления об ошибке записи; порядок записи в терминал.
- `lazyComponent` по-прежнему не использует `React.lazy` и рендерит пусто, пока чанк грузится; prefetch не меняется.

## Критерий проверки

- Пункт 1: Юнит-тест на `TerminalSession` с моком `termWrite`, который всегда падает: 5 вводов, между ними ждём завершения записи; в `useNotifications` одна запись.
- Пункт 3: Юнит-тест с загрузчиком, который падает один раз и потом резолвится: рендерим, ждём, жмём Retry (или проматываем таймер), проверяем, что отрисовался настоящий компонент. Сейчас падает.

## Открытые вопросы

- Пункт 1: прекращать ли запись после первой ошибки или достаточно `key`? Навскидку `key` хватит как первого шага.
- Пункт 3: кнопка или автоповтор? Кнопка — новый видимый элемент UI, его нужно проверить в Islands Light и Islands Dark.

## Текст для GitHub issue

### 1

Title: Terminal write failures raise a new sticky error notification for every write

**Summary**

`TerminalSession.write` posts an error notification without a `key` on every failed write. When the PTY becomes unwritable while the tab still has a `ptyId`, each keystroke batch adds another identical sticky error balloon and history entry.

**Mechanism**

1. The PTY behind a tab stops accepting writes (remote connection lost, process died before `terminalExited` arrives); `ptyId` is still set.
2. The user keeps typing; `input()` calls `write()`, which serialises writes and merges keystrokes typed during a pending write (`src/features/terminal/session.ts:1197-1217`).
3. Each failed `termWrite` calls `notifications().notify({ level: "error", title: "Cannot write to terminal", … })` without `key` (`session.ts:1204-1210`).
4. Error balloons are sticky (`src/workbench/notificationStore.ts:116,125-128`; logged ones fade after 5 minutes of active window time), so the balloon stack and the 200-entry history fill with duplicates and hide other balloons.

**Expected vs actual**

- Expected: one error notification per terminal while writes keep failing.
- Actual: one notification per failed write.

**Proposed fix**

Pass `key: \`terminal.write.${this.key}\`` so the store replaces the previous notification (`notificationStore.ts:305-308`). Optionally stop writing to that PTY after the first failure until the session restarts or reattaches.

**How to verify**

Unit test on `TerminalSession` with a `termWrite` mock that always rejects: send 5 inputs, letting each write settle; assert `useNotifications` holds one item. The mechanism is confirmed by reading the code; the trigger (write failing before `terminalExited`) was not reproduced.

### 3

Title: A lazily loaded view stays blank for the session after one failed chunk load

**Summary**

`lazyComponent` (`src/ui/lazy.tsx:26-57`) resets its loader after a failed dynamic import so it can retry, but the component's effect depends only on `[Component]`, which stays `null`, so the retry never happens while the component is mounted. The view renders nothing, with no error and no way to retry.

**Mechanism**

1. A tool window or dialog built with `lazyComponent` is shown for the first time; `get()` starts the import.
2. The import fails once (I/O error, dev server restart, remote webview hiccup). `get()` clears `pending`; the component logs `could not load view`.
3. The effect does not run again because `Component` is still `null`.
4. Tool windows stay mounted after first show, and `lazyWhen` keeps its child mounted (`src/ui/lazy.tsx:66-78`), so the view stays blank until the window reloads.

**Expected vs actual**

- Expected: the view retries or offers a Retry action.
- Actual: an empty island for the rest of the session.

**Proposed fix**

On failure, set an error state and render a small placeholder with a Retry button (text through the catalog), or retry automatically a few times with backoff by bumping a retry counter in the effect dependencies.

**How to verify**

Unit test with a loader that rejects once and then resolves: render, flush, trigger the retry (button or timer), assert the real component renders. Fails today. Found by static code review; not reproduced in the running app.

## Снято при сверке 2026-12-22

Код сверяли с upstream/main 87f5a2882, ничего не запускали. Номера оставшихся пунктов прежние.

- Пункт 2 (перемер строк `Tree`): не стоит делать без замера. Перемер идёт раз в кадр и только по смонтированным строкам (`Tree.tsx:232-287`), а зависимость от `props` стоит намеренно, рядом комментарий: содержимое может изменить внутреннюю ширину без изменения видимой (`Tree.tsx:304`). Убрать её — риск неверной ширины в проектном дереве.

## Решение

- Решение: берём с поправкой
- Приоритет: P2, сложность S
- Что поправить в proposal перед apply: при apply разбить на отдельные PR по пунктам (два независимых PR). Пункты:
  - Ошибки PTY (P2, S): берём. Добавить ключ `terminal.write.${this.key}`, не прекращать запись после первой ошибки. Ключ убирает дубли в истории, но `notificationStore.ts:208–217` по-прежнему может давать звук и системные уведомления.
  - Ошибка lazy-загрузки (P2, S): берём. Ограниченные повторы с задержкой, очисткой таймера и состоянием окончательной ошибки. Учесть `lazyWhen`, чтобы заглушка закрытого диалога не появлялась поверх IDE. Ключ `Retry` уже есть в обоих каталогах, новое сообщение об ошибке добавить в оба, использовать штатный `Button`.
- Порядок и зависимости: ключ терминала делаем до изменения политики балунов в review-ui-balloon-fade-queue. Lazy retry и балуны согласовать по новым текстовым ключам. Общие файлы: `src/ui/lazy.tsx`, `src/features/terminal/session.ts`, каталоги `en.json` и `zh.json`. Дедупликацию делать через существующий механизм `key`, без общей переделки `notificationStore.ts`.
- Не проверено: сценарий длительно неисправного PTY.
- Уточнение от 2026-12-22: пункт 3 пересекается по `src/ui/lazy.tsx` с открытым PR #12273, он правит только `prefetchLazyComponents`. Сбой загрузки скрипта в WebView2 мейнтейнер уже чинил для стартовой страницы (#12227), ленивых окон та правка не касается.

## Итог

Дата: 2026-12-24. Код читали на upstream/main 0fa5739f7, ничего не собирали и не запускали.

Вердикт: пункты 1 и 3 вынесены в `review-ui-terminal-write-error-flood` и `review-ui-lazy-view-retry`, в пакете ничего не осталось.

Причина: одна проблема на PR.

Что осталось реальным, но не стоит PR:

- Пункт 2: перемер строк `Tree`, без замера не трогаем.
