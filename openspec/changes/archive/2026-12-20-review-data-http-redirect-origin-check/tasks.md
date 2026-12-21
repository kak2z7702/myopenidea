Начинаем после слияния `http-body-file-project-boundary` (общий `exec.rs`): сначала ребейз ветки на него. Работаем в crate `ide-http`.

## 1. Тесты, которые падают до фикса (crate ide-http)

- [x] 1.1 Тест `redirect_to_another_port_of_the_same_host_drops_credentials` в модуле `tests` в `crates/ide-http/src/exec.rs`, рядом с `cross_host_redirect_keeps_the_method_but_drops_authorization`: два слушателя `127.0.0.1` на разных портах, `Authorization` и `Cookie` на втором отсутствуют, на первом есть. Проверка: `cargo nextest run -p ide-http -E 'test(redirect_to_another_port)'` до правки `request_to` падает.
- [x] 1.2 Табличный тест `request_to` без сети: тот же origin, `:443` и `:80` по умолчанию, `http://a:80` и `https://a:80`, https на http, смена порта, другой хост, цепочка `https://a`, `https://b`, `https://a` (получает) и `http://a` (не получает); заголовки `Authorization`, `Cookie`, `Proxy-Authorization` и `X-Request-Id`. Проверка: `cargo nextest run -p ide-http -E 'test(request_to_origin)'` до правки падает на строках со сменой схемы и порта.
- [x] 1.3 Юнит-тест `same_origin`: регистр хоста, порт по умолчанию, различие схемы при одном порте. Проверка: тест не компилируется до задачи 2.1, это ожидаемо; после неё проходит.

Точка остановки: убедиться, что 1.1 и 1.2 падают по нужной причине (заголовок дошёл до другого origin), и только потом идти дальше.

## 2. Сравнение origin (crate ide-http)

- [x] 2.1 Добавить приватную `same_origin(&Url, &Url)` по схеме, `host_str()` и `port_or_known_default()`; в `request_to` заменить `same_host` на `same_origin(url, original)`. Проверка: `cargo nextest run -p ide-http -E 'test(redirect) | test(same_origin) | test(request_to_origin)'` → новые и старые тесты редиректов проходят.
- [x] 2.2 Привести комментарии: у `SENSITIVE_HEADERS`, `request_to` и `execute` «другой хост» заменить на «другой origin», сохранив причину (возврат на исходный origin возвращает заголовки). Проверка: `grep -n "another host\|across hosts" crates/ide-http/src/exec.rs` → пусто.
- [x] 2.3 Прогнать crate целиком. Проверка: `cargo nextest run -p ide-http` → без ошибок; `cargo fmt --all` → без diff.

## 3. Документация

- [x] 3.1 Добавить в пункт про редиректы в `docs/en/guide/http-client.mdx` и `docs/zh/guide/http-client.mdx`: `Authorization`, `Cookie` и прокси-заголовки уходят дальше, только если схема, хост и порт совпадают с исходным запросом. Проверка: `npx mint broken-links` в `docs/` → без ошибок.

## 4. Проверка

- [x] 4.1 Один раз в конце: `cargo clippy -p ide-http --all-targets -- -D warnings` → без предупреждений.
- [x] 4.2 Руками на двух локальных слушателях (`python3 -m http.server` не подойдёт, нужен ответ 301): запрос с `Authorization` и редирект на другой порт того же хоста. Проверка: в логе слушателя нет заголовка; результат приложить к PR как «до и после».

Точка остановки: показать пользователю diff `exec.rs`, результат 4.2 и ответы на открытые вопросы из design.md. К PR с пометкой `needs-decision` не переходим без решения мейнтейнера.

## 5. Завершение

- [x] 5.1 Сверить `specs/http-client-redirects/spec.md` с тем, что получилось: список заголовков, правило порта по умолчанию, сценарии. Проверка: `openspec validate review-data-http-redirect-origin-check` → valid.
- [x] 5.2 Убрать из deltas историю («было → стало»), имена changes и пути. Проверка: `grep -rn "было\|раньше\|прежн\|exec.rs" openspec/changes/review-data-http-redirect-origin-check/specs` → пусто.
- [x] 5.3 Перед archive в tasks.md нет `[ ]`. Проверка: `grep -n "\[ \]" openspec/changes/review-data-http-redirect-origin-check/tasks.md` → пусто.
