# Дизайн: ключ у ошибки записи

Код читали на upstream/main 0fa5739f7, ничего не собирали и не запускали. Правим `src/features/terminal/session.ts` и `src/features/terminal/session.test.ts`.

## Решение

В `TerminalSession.write` добавляем в вызов `notify` поле:

```ts
key: `terminal-write-${this.key}`,
```

`notify` в `src/workbench/notificationStore.ts` убирает прежнюю запись с тем же `key` и ставит новую первой. Так уже сделано для завершённых команд: `terminal-done-<вкладка>` в `completion.ts`.

`this.key` — постоянный ключ сессии. `ptyId` не подходит: после перезапуска вкладки он другой, и старая ошибка осталась бы рядом с новой.

## Почему не прекращаем запись

Удалённое окно может восстановить связь, а программа — начать читать ввод. Если остановить запись после первой ошибки, нужен признак, когда её возобновить, а его нет.

## Крайние случаи

- Пользователь закрыл уведомление и печатает дальше: оно появится снова. Это правильно, ввод всё ещё теряется.
- Ошибку нельзя скрыть через Don't Show Again: `canSuppress` для уровня `error` ложно. Поэтому ключ на вкладку не засоряет список скрытых.

## Не трогаем

`notificationStore.ts`, `Notifications.tsx`, очередь записи (`writing`, `queuedWrite`), тексты.

## Чем доказываем

`session.test.ts` подменяет `notifications()` функцией `workbench.notify`. Новый тест направляет её в настоящую `notify` из `@/workbench/notificationStore` и смотрит на `useNotifications`. Вид не меняется, снимки не нужны.

## Риски

Есть тест `shows rejected terminal input instead of silently discarding it`, он сравнивает аргумент целиком. В нём появится `key`, это ожидаемая правка.
