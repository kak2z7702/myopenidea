# Дизайн: повтор загрузки в LazyComponent

Решение ниже на сборке не подтвердилось: в WebKit повтор не делает нового запроса, в Chromium окно возвращается без своих стилей. Факты и условия продолжения — в `proposal.md`, раздел «Проверка на сборке 2026-12-24». До решения мейнтейнера или найденной причины этот design не применять.

Код читали на upstream/main 0fa5739f7, ничего не собирали и не запускали. Правим `src/ui/lazy.tsx` и `src/ui/lazy.test.tsx`.

## Решение

Константа рядом с `LazyOptions`:

```ts
/** Pauses before a view whose code failed to load is loaded again. */
const RETRY_DELAYS = [1000, 3000, 10_000];
```

В `LazyComponent`:

```tsx
const [attempt, setAttempt] = useState(0);
useEffect(() => {
  if (Component) return;
  let live = true;
  let timer: ReturnType<typeof setTimeout> | undefined;
  get().then(
    (c) => live && setComponent(() => c),
    (e: unknown) => {
      console.error("could not load view", e);
      const delay = RETRY_DELAYS[attempt];
      // A mounted view has no other occasion to load: tool windows stay mounted once shown.
      if (live && delay !== undefined) timer = setTimeout(() => setAttempt(attempt + 1), delay);
    },
  );
  return () => {
    live = false;
    clearTimeout(timer);
  };
}, [Component, attempt]);
```

`get()` не меняем: после ошибки он уже готов к новому вызову.

## Почему повтор в компоненте, а не в `get()`

Через `get()` идут и `preload()`, и загрузка заранее. Там повтор задержал бы вызывающий код на 14 секунд, а результат никто не ждёт на экране.

## Крайние случаи

- Компонент размонтировали во время паузы: таймер снят, загрузок больше нет.
- Один ленивый компонент показан в двух местах. Обе копии ждут один `pending`, обе запустят повтор, и `get()` снова склеит их в один вызов.
- Диалог на `lazyWhen` закрыли до успеха. Он останется смонтированным и загрузится, но сам решает, что показывать закрытым.
- Чужой код успел загрузить модуль во время паузы: `get()` вернёт готовый результат.

## Не трогаем

`lazyWhen`, `prefetchLazyComponents`, каталоги строк, `src/platform/boot.ts`.

## Чем доказываем

Тесты с поддельными таймерами в `lazy.test.tsx`. Вида у правки нет: на экране появляется то же содержимое, только позже.

## Риски

- Тест другой фичи с намеренно падающим загрузчиком и поддельными таймерами увидит лишние вызовы. Покажет полный прогон.
