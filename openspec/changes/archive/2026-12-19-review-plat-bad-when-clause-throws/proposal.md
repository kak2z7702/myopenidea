# Опечатка в when-условии плагина ломает проверку всех действий

Тип — баг. Нашли статическим ревью снимка main. Путь по коду подтверждён для платформенной части. Серверную проверку манифеста плагина не смотрели: поиск `when` в `crates/ide-plugin/src` проверки не показал, но манифест может разбираться в другом месте.

## Проблема

1. Автор плагина объявляет команду с `when`, в котором опечатка, например `editorFocus &&` или `a ==`. `src/features/plugins/corePoints.tsx:278` передаёт `decl.when` в `registerAction` как есть, то же делает `src/features/plugins/uiPoints.tsx:492` для пункта меню. Строку никто не проверяет до регистрации.
2. Позже кто-то вызывает `isActionEnabled(action)` (`src/platform/actions.ts:263`). Она зовёт `evaluateWhen(action.when, ctx)`, тот зовёт `compileWhen` (`src/platform/context.ts:70-130`). Парсер бросает `Error` (`expected key in when clause`, `unexpected trailing tokens` и т. п.).
3. Ошибка в кэш не попадает: `cache.set` стоит после успешного разбора (`context.ts:129`). Каждый вызов заново токенизирует строку и снова бросает.
4. У `isActionEnabled` нет `try/catch`. Её зовёт диспетчер горячих клавиш для каждого действия, привязанного к нажатой клавише (`src/platform/keymap.ts:776-778`, цикл на `:1141-1155`). Остальные вызывающие (меню, панели, Find Action) мы не читали.
5. Исключение вылетает из обработчика `keydown` на фазе capture. Здесь расходится: действия, которые стоят в порядке приоритета после плагинного, до проверки не доходят, и клавиша для них мёртвая. Если список действий считает `isActionEnabled` прямо в рендере, исключение может уронить весь popup.

Где именно проблема: `compileWhen` бросает на плохом выражении и не запоминает отказ, а вызывающие код не ловят исключение.

## Что меняем

- `compileWhen` на плохом выражении один раз пишет ошибку в лог (через существующий `logError`), кладёт в кэш предикат, который всегда возвращает `false`, и возвращает его. Следующие вызовы берут его из кэша.
- Не меняем грамматику when-условий.
- Дополнительно, отдельным шагом, можно проверять `when` плагина при регистрации и показывать автору ошибку. Это делать или нет, см. открытые вопросы.

## Не меняется

- Грамматика и семантика корректных when-условий.
- Порядок приоритета действий на одну клавишу.
- Когда `when` пустой, условие по-прежнему всегда истинно.

## Критерий проверки

- Юнит-тест в `src/platform`: `evaluateWhen("a &&")` не бросает и возвращает `false`; повторный вызов не токенизирует заново.
- Тест диспетчера: два действия на одну клавишу, у первого в приоритете плохой `when`, у второго нормальный. Второе должно выполниться.
- Тесты не писали и не запускали. Реальный плагин с опечаткой в стенде не прогоняли.

## Открытые вопросы

- Валидирует ли бэкенд `when` в манифесте плагина, не проверяли. Если валидирует, остаются только дефекты, которые пропустила валидация.
- Нужна ли при падении «тихая» ложь или заметная ошибка в UI плагина. Предлагаем: лог один раз и `false`, как сейчас ведут себя неизвестные ключи. Хотим подтверждения мейнтейнеров.
- Остальных вызывающих `isActionEnabled` и `evaluateWhen` мы не читали, поэтому оценка «может уронить popup» — предположение по коду, не воспроизведённое.

## Решение

- Берём. Оценка: P1, сложность S. Один плохой плагин не должен отключать клавиши других.
- Файлы: `src/platform/context.ts` (основной), тесты рядом. Пересечений с другими `review-*` change не нашли. Правка `keymap.ts` из `review-core-minor-fixes` (индекс привязок) не мешает: мы `keymap.ts` не трогаем.

## Текст для GitHub issue

Title: A plugin `when` clause that fails to parse makes every action-enablement check throw

**Summary**

`compileWhen` throws on an invalid `when` expression and does not cache the failure. `isActionEnabled` has no `try/catch`, so one plugin command with a typo in `when` makes the keydown dispatcher throw for every key that action is bound to, and the actions after it in priority order never run. Confirmed by reading the platform code; not reproduced in the running app, and the plugin manifest validation was only grepped, not traced.

**Mechanism**

1. A plugin command declares `when: "editorFocus &&"`. `src/features/plugins/corePoints.tsx:278` and `src/features/plugins/uiPoints.tsx:492` pass it to `registerAction` unchanged.
2. `isActionEnabled` (`src/platform/actions.ts:263`) calls `evaluateWhen` and then `compileWhen` (`src/platform/context.ts:70-130`), which throws (`unexpected trailing tokens` / `expected key`).
3. The result is cached only on success (`context.ts:129`), so every call re-tokenizes and re-throws.
4. The keydown dispatcher calls it through `actionEnabledForKey` (`src/platform/keymap.ts:776-778`, loop at `:1141-1155`). The exception escapes the capture-phase handler.
5. Actions that come later in the priority order for that key are never checked.

**Expected vs actual**

- Expected: an invalid `when` disables that one action (and is reported once); other actions keep working.
- Actual: the exception propagates out of the key handler; callers that evaluate enablement during render can throw there too (callers other than the dispatcher were not read).

**Proposed fix**

On a parse error in `compileWhen`, log once, cache and return a predicate that is always `false`. Optionally validate `when` when a plugin is registered.

**How to verify**

- Unit test: `evaluateWhen("a &&")` does not throw and returns `false`.
- Dispatcher test: two actions on one key, the higher-priority one with a bad `when`; the other must run.
- Not measured or run yet.
