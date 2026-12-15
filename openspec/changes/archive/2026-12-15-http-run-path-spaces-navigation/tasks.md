Код — в worktree `.worktrees/http-run-path-nav`, ветка `fix/http-run-path-spaces-navigation`. Rust не меняем.

## 1. Граница ссылки и тесты

- [x] 1.1 Добавить в `src/features/http-client/fileNavigation.test.ts` пары из design.md (путь с пробелом, переопределения, `#имя`, пустая цель, `.rest`, `import`) и убедиться, что новые падают на старом коде. Проверка: `pnpm vitest run src/features/http-client/fileNavigation.test.ts` → новые тесты падают.
- [x] 1.2 Переписать `fileReferenceAt` в `src/features/http-client/fileNavigation.ts`: для `run` брать цель по правилу `split_overrides`, без lookbehind. Проверка: `pnpm vitest run src/features/http-client/fileNavigation.test.ts` → все тесты зелёные.
- [x] 1.3 Прогнать тесты фичи целиком. Проверка: `pnpm vitest run src/features/http-client` → без падений.

## 2. Типы, линтер, форматирование

- [x] 2.1 Проверка: `pnpm typecheck` → без ошибок.
- [x] 2.2 Проверка: `pnpm lint` → без ошибок.
- [x] 2.3 Проверка: `pnpm format:check` → без замечаний.
- [x] 2.4 Проверка: `pnpm knip` → без новых замечаний.

## 3. Проверка в приложении

- [x] 3.1 Запустить `pnpm dev:app` в worktree, убедиться по `pnpm dev:status`, что порт MCP относится к этому worktree. Проверка: `pnpm dev:status` → порт и каталог worktree.
- [x] 3.2 В проекте с `api cases/login.http` и `orders.http` со строкой `run ./api cases/login.http (@host=x.test)`: ⌘-клик по `api`, пробелу и `login.http` ведёт в один файл; на `(@host…)` и в `run #имя` ссылки нет. Проверка: скриншоты в `target/verify-nav/` и результат клика в отчёте.
- [x] 3.3 То же в Islands Light и Islands Dark и в узком окне. Проверка: скриншоты в `target/verify-nav/`.
- [x] 3.4 То же для файла `.rest`. Проверка: скриншот в `target/verify-nav/`.

## 4. Сверка deltas

- [x] 4.1 Сверить `specs/http-import-run/spec.md` с итогами apply и убрать из MODIFIED историю. Проверка: `openspec validate http-run-path-spaces-navigation --strict` → valid.
- [x] 4.2 Проверить, что фраза про `⌘`-клик в `docs/en/guide/http-client.mdx` и `docs/zh/guide/http-client.mdx` не стала неверной. Проверка: `grep -n "click" docs/en/guide/http-client.mdx` → описание по-прежнему верно. Правка не нужна, фразы en и zh сверены.
