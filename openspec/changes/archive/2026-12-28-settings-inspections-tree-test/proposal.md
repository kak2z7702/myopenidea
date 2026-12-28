# Тест дерева инспекций: группа Cargo теперь называется Dependencies

Тип: починка теста, поведение не меняется. Нашли по красному CI в PR 14445.

## Проблема

1. PR 14261 (коммит 71df693cf) переименовал группу инспекции «Newer dependency version available» из `Cargo` в `Dependencies` (`src/platform/inspections.ts`): проверка теперь смотрит ещё и каталоги версий Gradle и POM.
2. Тест «groups servers by language…» в `src/features/settings/__tests__/inspections.test.ts` по-прежнему ждёт `Cargo`. Здесь проблема: название в коде и в тесте расходится.
3. Тест падает на чистом `main` (проверили на abf528bf2), поэтому проверка Frontend красная у PR, которые CI собирает с этим `main`.

## Что меняем

В ожидаемом списке групп `Cargo` заменяем на `Dependencies`. Порядок по алфавиту сохраняется.

## Не меняется

Код приложения, названия групп, остальные тесты.

## Критерий проверки

Тест падает на `main` и проходит с правкой; `pnpm vitest run src/features/settings src/platform` без падений.

## Состояние

PR l0ng-ai/openidea#14463 влит. Локально 3002 теста прошли, 12 пропущены.
