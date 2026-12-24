# Дизайн: пересчёт после сборки ждёт текущую операцию

Описание соответствует коммиту 0ca6fd782 в `fix/nuget-survives-build`. Правим `src/features/dotnet/store.ts` и `src/features/dotnet/store.test.ts`.

## Что есть сейчас

- Все операции идут через `task(work, afterSuccess)`. Она первым делом отменяет предыдущую: `controller?.abort()`. Для действий пользователя это верно: новый поиск заменяет старый.
- `busy` в `useDotnet` истинно ровно пока идёт задача. `task` ставит его синхронно, а снимает в `finally` последней задачи.
- `buildDotnet` отдаёт сборку окну Build и `busy` не ставит. По окончании `onDone` зовёт `task` для пересчёта проекта и так отменяет чужую операцию.

## Решение

Ждать в `onDone`, пока `busy` не станет ложным. Рядом с `task` стоит `taskEnd`, наружу её не экспортируем:

```ts
/** Resolves when the running task ends. */
function taskEnd() {
  return new Promise<void>((resolve) => {
    const off = useDotnet.subscribe((s) => {
      if (s.busy) return;
      off();
      resolve();
    });
  });
}
```

В `buildDotnet` запоминаем корень проекта сразу после проверки `target`, а `onDone` делаем асинхронной. Цикл ожидания стоит прямо в ней:

```ts
const root = useProject.getState().project?.root;
...
const onDone = async (success: boolean) => {
  if (!success || solution) return;
  // A build doesn't make the store busy, so a package change can be running: `task` would abort it.
  // Checked here, not in an async helper: a second finished build must see the task the first one starts.
  // oxlint-disable-next-line no-await-in-loop -- another task can start before this one resumes
  while (useDotnet.getState().busy) await taskEnd();
  if (useProject.getState().project?.root !== root) return;
  ...
  return task(/* как раньше */);
};
```

Тело `task(...)` и `afterSuccess` не меняем. Модель внутри читается через `getState()` уже после ожидания, поэтому результат установки не затрётся.

## Инварианты

- Между последней проверкой `busy` и вызовом `task` нет `await`. Иначе успеет начаться другая операция, и мы её отменим.
- Нужен именно цикл. Если закончились две сборки, обе ждут одного события: первая запустит пересчёт и снова поставит `busy`, вторая должна ждать дальше.
- Цикл нельзя выносить в async-функцию. Возврат из неё откладывает продолжение `onDone` ещё на один шаг очереди микрозадач. Когда две сборки ждут одну установку, обе успевают увидеть `busy` ложным раньше, чем первая вызовет `task`, и вторая отменяет пересчёт первой: после Restore проверка пакетов проходит один раз вместо двух.
- `build.dotnetCommand` ждёт `onDone`, поэтому `executeAction` завершится позже. `onDone` по-прежнему возвращает промис задачи.

## Крайние случаи

- Cancel во время ожидания. `cancelDotnet` прерывает установку, `busy` снимается, пересчёт проходит.
- Смена проекта. `resetDotnet` снимает `busy`, ожидание заканчивается, корень другой, выходим. Без проверки корня пересчёт отменил бы сканирование нового проекта, а после Restore запустил бы проверку пакетов старого.
- Идёт первое сканирование решения. Сейчас сборка его обрывает, после правки ждёт.
- Операция зависла. Пересчёт не начнётся до Cancel. Сборка уже закончена, остальное работает.

## Почему не иначе

- Отдельный контроллер для установки: две задачи одновременно писали бы в одну `model`, и последняя затёрла бы другую.
- Очередь внутри `task`: действия пользователя перестали бы заменять друг друга.

## Не трогаем

`task`, `cancelDotnet`, `resetDotnet`, `reloadDotnet`, `changePackage`, `edit.ts`, `index.ts`, `src/features/build`, `NugetView.tsx`. Новых строк для пользователя нет.

## Чем доказываем

Vitest с отложенным ответом `dotnet()`: проверяем сигнал отмены, порядок, итоговый список и две сборки во время одной установки. Вид окна не меняется, снимки экрана не нужны.

## Риски

- Тест, который сам ставит `busy: true` и зовёт `buildDotnet`, зависнет. В `store.test.ts` таких нет, остальные покажет прогон папки.
