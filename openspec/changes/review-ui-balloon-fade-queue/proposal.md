# Не держать в очереди балуны уведомлений сверх трёх видимых

Тип — исправление бага. Нашли при статическом ревью main, в приложении не воспроизводили.

## Проблема

Таймер исчезновения балуна живёт в компоненте `Balloon` (`src/workbench/Notifications.tsx:66-82`). `Balloons` рендерит только три самых новых уведомления с `balloon: true` (`Notifications.tsx:19`, `106-121`). У остальных таймера нет, и флаг `balloon` у них остаётся `true`.

1. Сборка или внешний агент за секунду присылают 8 info-уведомлений. `notify()` добавляет их все с `balloon: true` (`src/workbench/notificationStore.ts:178-206`).
2. `Balloons` рендерит три самых новых. Каждый `Balloon` запускает свой таймер на 10 секунд (`BALLOON_TIMEOUT.info`, `notificationStore.ts:116`). Пять более старых не смонтированы. Здесь расходится: время их показа не идёт, хотя они уже «показаны» с точки зрения стора.
3. Через 10 секунд три видимых балуна закрываются через `dismissBalloon`. На следующем рендере монтируются следующие три, каждый со свежим таймером на 10 секунд. Пользователь видит их через 10 секунд после события.
4. Последние два появляются ещё через 10 секунд. Пачка из N уведомлений держит балуны на экране примерно N / 3 × 10 секунд, и сообщения на экране всё старее.
5. Хуже, когда на экране три липких балуна (ошибки или группа с настройкой sticky). Ошибка в истории исчезает через 5 минут активного окна (`STICKY_BALLOON_TIMEOUT`, `notificationStore.ts:122-128`), ошибка без записи в историю висит до закрытия. Все info и warning после них ждут без таймера и всплывают разом, когда ошибки закроются, через минуты после события.

Пользователь может сбросить очередь, открыв окно Notifications: `markAllNotificationsRead` снимает `balloon` со всех записанных в историю (`notificationStore.ts:251-255`). Но об этом надо знать.

В IntelliJ IDEA каждый балун гаснет по своему расписанию, старые не ждут за новыми.

Где именно проблема: таймер показа запускает рендер, а рендер ограничен тремя балунами, поэтому скрытые балуны не стареют.

## Что меняем

Предлагаем меньший вариант: когда уведомление вытесняется из трёх видимых, стор снимает с него `balloon` (для записанных в историю оно остаётся непрочитанным в окне Notifications; незаписанное удаляется, как в `dismissBalloon`). Так ведёт себя IDEA.

Запасной вариант, если решим, что вытеснять нельзя: перенести срок показа в стор. `notify()` запоминает дедлайн для нелипких балунов, а «умная» пауза при неактивном окне и наведении мыши работает от стора, а не от компонента. Он больше по объёму, выбираем на ревью.

## Не меняется

- Не больше трёх балунов на экране.
- Таймауты: 10 секунд для info и warning, 5 минут активного окна для липких в истории.
- Пауза таймера при наведении и неактивном окне.
- История в окне Notifications (до 200 записей) и замена уведомлений с одинаковым `key`.
- Склейка системных уведомлений ОС.

## Критерий проверки

Компонентные тесты с фейковыми таймерами:

1. Шлём 5 info-уведомлений, проматываем 10 секунд, проверяем, что балунов на экране нет. Сейчас появляются два старых.
2. Шлём 3 ошибки и 1 info, проматываем 10 секунд, закрываем ошибки, проверяем, что info-балун не появился. Info при этом остаётся непрочитанным в окне Notifications.

Плюс проверка в приложении в Islands Light и Islands Dark, что стек балунов выглядит как раньше. Не проверяли.

## Открытые вопросы

- В приложении не воспроизводили, путь подтверждён чтением кода.
- Какой вариант берём: вытеснение (меньше кода, как в IDEA) или дедлайн в сторе? Это меняет видимое поведение балунов, поэтому, по правилам репо, issue стоит пометить `needs-decision`, если мейнтейнеры захотят решить сами.
- Нужно ли не вытеснять балун, пока на нём курсор? Навскидку да, иначе он исчезнет из-под мыши.

## Текст для GitHub issue

Title: Notification balloons beyond the visible three never start their fade-out and surface late

**Summary**

The fade-out timer of a balloon is a `setTimeout` inside the rendered `Balloon` component. `Balloons` renders only the newest three notifications with `balloon: true`, so older ones have no timer and keep `balloon: true`. They appear later, one batch at a time, with fresh timers, long after the event they describe.

**Mechanism**

1. A build or an external agent posts 8 info notifications within a second. `notify()` stores all of them with `balloon: true` (`src/workbench/notificationStore.ts:178-206`).
2. `Balloons` renders the newest 3 (`src/workbench/Notifications.tsx:19`, `106-121`); each `Balloon` starts a 10 s timer (`Notifications.tsx:66-82`, `notificationStore.ts:116`). The other 5 are not mounted and have no timer.
3. After 10 s the visible three are dismissed; the next three mount with fresh 10 s timers and are shown 10 s after their event.
4. A burst of N notifications keeps balloons on screen for about N/3 × 10 s, showing increasingly stale messages.
5. With three sticky balloons on screen (errors, or a group set to sticky), every later info/warning balloon waits without a timer. Logged sticky balloons fade after 5 minutes of active window time (`STICKY_BALLOON_TIMEOUT`, `notificationStore.ts:122-128`), unlogged ones stay until closed; then the waiting balloons surface at once.

Opening the Notifications tool window clears the queue (`markAllNotificationsRead`, `notificationStore.ts:251-255`), but users have no reason to know that.

**Expected vs actual**

- Expected: each balloon fades on its own schedule, as in IntelliJ IDEA; older balloons do not queue behind newer or sticky ones.
- Actual: balloons beyond the visible three wait without a timer and are shown later.

**Proposed fix**

Smaller option: when a notification is pushed out of the visible three, clear its `balloon` flag in the store (it stays unread in the Notifications tool window if logged; unlogged ones are removed, as `dismissBalloon` does). Alternative: keep a fade-out deadline in the store, set by `notify()`, with the existing pause on hover and inactive window driven from the store. This changes visible behaviour, so it may need a maintainer decision.

**How to verify**

Component tests with fake timers:

1. Notify 5 info notifications, advance 10 s, assert no balloon is rendered (today two older balloons appear).
2. Notify 3 errors and 1 info, advance 10 s, dismiss the errors, assert the info balloon does not appear and the info item is still unread in the tool window.

Found by static code review; not reproduced in the running app.

## Решение

- Решение: ждёт мейнтейнера (Codex поставил DECIDE; ниже принятый вариант, его нужно подтвердить)
- Приоритет: P2, сложность M
- Что поправить в proposal перед apply: в proposal перепутан порядок очереди. Новое info вытесняет старую ошибку, то есть за новыми ждут именно старые уведомления. Второй предложенный тест может пройти уже сейчас, правильный сценарий: сначала info, затем три ошибки. Подтверждено частично: зависание окна не подтверждено, ущерб в устаревших всплывающих сообщениях после массовых событий.
- Порядок и зависимости: сначала ключ `terminal.write.<key>` из review-ui-minor-fixes, потом политика балунов. Общие файлы: `src/workbench/{Notifications.tsx,notificationStore.ts}`. С lazy retry из review-ui-minor-fixes согласовать новые текстовые ключи. С review-feat-b-graphql-discovery-retry-loop можно параллельно, если GraphQL меняет только вызывающую сторону: очередь балунов цикл discovery не лечит.
- Не проверено: поведение IntelliJ IDEA независимо не проверяли. Переполнение тремя защищёнными балунами нужно согласовать отдельно. Запуски приложения и тесты не выполнялись.

### Принятое решение

- Вариант 3: вытесняем записанные в историю уведомления (они остаются непрочитанными в истории), незаписанные sticky защищаем до явного закрытия, срок жизни остальных незаписанных считаем независимо от монтирования балуна, балун под курсором и с клавиатурным фокусом не трогаем.
- Почему: так интерфейс остаётся спокойным, история доступна, важные действия не теряются (DESIGN.md:138–142, PRODUCT.md:62–73). Это вариант, рекомендованный Codex, он не противоречит CLAUDE.md.
- Мейнтейнеру подтвердить: политику выбора трёх видимых балунов и поведение при переполнении тремя защищёнными. Это смена поведения по умолчанию, по CLAUDE.md нужен `needs-decision`.

## Сверка 2026-12-22

Сверяли с upstream/main 87f5a2882 чтением кода, ничего не запускали. Проблема на месте. Если этот раздел расходится с текстом выше, верен он.

- Места: `MAX_BALLOONS` — `src/workbench/Notifications.tsx:21`, таймер — в `Balloon` того же файла, выборка трёх новых — в `Balloons`, строка 121; `balloonTimeout` — в `notificationStore.ts`.
- Недавние PR о балунах (#11990, #12198, #12284) добавили отключение отдельных уведомлений, очередь они не меняли.
- Нужно решение мейнтейнера.
