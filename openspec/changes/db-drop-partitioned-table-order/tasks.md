# Задачи

## 1. Тесты, падающие на текущем коде

- [x] 1.1 В `src/features/database/dropTableSelection.test.tsx` добавить тесты на источнике `pg` (PostgreSQL), узлы с `table.parent`, список таблиц схемы в `useDatabase.setState({ tables: { [tablesKey(...)]: { status: "ok", value: [...] } } })`:
  - выбраны `orders`, `orders_p0`, `orders_p1`, `payments` в порядке дерева → в `dialog.objects` партиции раньше `orders`, `payments` на своём месте среди таблиц глубины 0;
  - вложенные: `orders`, `orders_p1`, `orders_p1_a`, `orders_p1_b` → `orders_p1_a`, `orders_p1_b` раньше `orders_p1`, та раньше `orders`;
  - выбраны `orders` и `orders_p1_a`, `orders_p1` не выбрана, но есть в списке схемы → `orders_p1_a` раньше `orders`;
  - вместе с ними выбрано представление → представление первым;
  - цикл по `parent` → порядок не зацикливается.
    Проверка: `pnpm vitest run src/features/database/dropTableSelection.test.tsx` → тесты порядка падают, тест на цикл и прежние проходят.

## 2. Порядок в tableDropTarget

- [x] 2.1 В `tableDropTarget` (`src/features/database/store.ts`) считать глубину таблицы как длину `partitionAncestors(schema, name, tables)` (`src/features/database/partitions.ts`) по полному списку таблиц схемы из `useDatabase.getState().tables`, и сортировать таблицы по убыванию глубины после правила «представления первыми»; сортировка стабильная. Обновить комментарий над функцией: почему партиции раньше родителя.
      Проверка: `pnpm vitest run src/features/database/dropTableSelection.test.tsx` → все тесты проходят.
- [x] 2.2 Проверки фронтенда. Проверка: `pnpm typecheck`, `pnpm lint`, `pnpm format:check`, `pnpm knip` → без ошибок.

## 3. Живая проверка

- [x] 3.1 (проверено через модуль стора в приложении, не кликами в диалоге: экран был заблокирован) На стенде из proposal (контейнер `oi-db-partitions`, схема `/tmp/db-drop-order/schema.sql`) повторить выделения из раздела «Проблема». Проверка: диалог Drop показывает партиции раньше `orders`, OK закрывает диалог без уведомления об ошибке, `psql` в контейнере показывает, что `orders`, все её партиции и `payments` удалены.
- [x] 3.2 То же в ручном режиме транзакций (Options › Transaction control: Manual), затем Commit. Проверка: ошибки нет, после Commit в `psql` выбранных таблиц нет.
- [x] 3.3 Случай `zz_events` с `a_events_1`, `a_events_2` и `customers`. Проверка: диалог закрывается без ошибки, все четыре таблицы удалены.

## 4. Сверка deltas

- [x] 4.1 Сверить `specs/database-tree/spec.md` этого change с итогами apply: сценарии совпадают с поведением, в тексте нет истории правок. Проверка: `openspec validate db-drop-partitioned-table-order --strict` → valid.
