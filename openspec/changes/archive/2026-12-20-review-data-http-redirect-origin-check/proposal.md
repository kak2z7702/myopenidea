# Не пересылать Authorization и cookies при редиректе с https на http и на другой порт

Тип — исправление (безопасность). Severity по ревью — medium.

## Проблема

Нашли при статическом ревью снимка `main`. По коду подтверждено, в приложении не воспроизводили.

1. Запрос к `https://api.example.com/login` идёт с заголовком `Authorization: Bearer …`.
2. Сервер или прокси по дороге отвечает `301 Location: http://api.example.com/login` либо уводит на `https://api.example.com:8443/`.
3. HTTP-клиент сам обходит редиректы (`crates/ide-http/src/exec.rs:456-490`). На каждом шаге `request_to` решает, пересылать ли чувствительные заголовки из `SENSITIVE_HEADERS` (`exec.rs:33`), сравнивая только `host_str()` (`exec.rs:411`). Хост тот же, значит все заголовки уходят дальше.
4. Здесь расходится: при понижении до http токен идёт открытым текстом, при смене порта он попадает в другой сервис на том же хосте. Собственная политика редиректов reqwest убирает эти заголовки, если отличается хост или порт, а браузеры не шлют `Authorization` на другой origin.

Где именно проблема: проверка «тот же хост» в `request_to` не учитывает схему и порт.

## Что меняем

Считаем редирект своим только если совпадают схема, хост и `port_or_known_default()`. С https на http чувствительные заголовки не пересылаем никогда. Поведение «вернуть заголовки, когда редирект снова пришёл на исходный адрес» (как в IntelliJ) оставляем для настоящего same-origin.

## Не меняется

- Набор статусов, на которые идём по редиректу, лимит шагов, смена метода на `GET` при 303.
- Сброс заголовков при переходе на другой хост и их возврат при возврате на исходный.
- Список `SENSITIVE_HEADERS`.

## Критерий проверки

Юнит-тест рядом с `cross_host_redirect_keeps_the_method_but_drops_authorization` (`exec.rs:907`): два loopback-слушателя на разных портах `127.0.0.1`, первый отвечает редиректом на второй. `Authorization` не должен дойти до второго. Отдельный случай https на http в тесте сделать сложнее, его покрываем юнит-тестом функции сравнения origin.

## Открытые вопросы

- Комментарий у `SENSITIVE_HEADERS` говорит, что IntelliJ убирает тот же набор и возвращает его при возврате на исходный хост. Учитывает ли IntelliJ схему и порт, мы не проверяли. Если нет, мы сознательно отходим от совместимости ради безопасности — подтвердите, что это ок.

## Текст для GitHub issue

Title: HTTP Client: redirects keep Authorization and cookies on an https-to-http downgrade and on a port change

**Summary**

The HTTP Client follows redirects itself and decides whether to re-send `Authorization`, `Cookie` and proxy credentials by comparing only the host name. A redirect from `https://host/` to `http://host/` or to `https://host:8443/` keeps the credentials. Confirmed by static review; not reproduced in the app.

**Mechanism**

1. A request to `https://api.example.com/login` carries `Authorization: Bearer …`.
2. The server (or a proxy) answers `301 Location: http://api.example.com/login`, or redirects to `https://api.example.com:8443/`.
3. The redirect loop (`crates/ide-http/src/exec.rs:456-490`) calls `request_to`, which computes `same_host = url.host_str() == original.host_str()` (`exec.rs:411`) and re-sends all `SENSITIVE_HEADERS` (`exec.rs:33`) when it is true.
4. On the downgrade the token goes over plain HTTP; on the port change it goes to a different service on the same host. reqwest's own redirect policy strips these headers when host or port differ, and browsers do not send `Authorization` cross-origin.

**Expected vs actual**

- Expected: sensitive headers are kept only when scheme, host and port all match, and never sent from https to http.
- Actual: they are kept whenever the host name matches.

**Proposed fix**

Treat a hop as same-origin only when scheme, host and `port_or_known_default()` match; never re-send sensitive headers from https to http. Keep the existing "restore on return to the original host" behaviour for true same-origin hops.

**How to verify**

Unit test next to `cross_host_redirect_keeps_the_method_but_drops_authorization` (`exec.rs:907`) with two loopback listeners on different ports of `127.0.0.1`: `Authorization` must not reach the second one. A unit test of the origin comparison covers https-to-http. Whether IntelliJ's HTTP Client checks scheme and port was not checked.

## Решение

- Решение: берём с поправкой, ждёт мейнтейнера (needs-decision, срочно: меняется политика пересылки заголовков по умолчанию)
- Приоритет: P0 (безопасность), сложность S
- Что поправить в proposal перед apply:
  - Сейчас сравнивается только `host_str()` (`exec.rs:411`) с исходным URL, поэтому смена схемы или порта не удаляет чувствительные заголовки (`Authorization`, `Cookie`, `Cookie2`, `WWW-Authenticate`, `Proxy-Authorization`). Добавить в proposal точное условие утечки и таблицу переходов: `https://a` на `http://a`, `https://a` на `https://a:8443`, `localhost:3000` на `localhost:8080` сохраняют заголовки; `https://a` на `https://b` защищён; цепочка `https://a`, `https://b`, `http://a` восстанавливает заголовки на последнем переходе.
  - Тесты: одинаковые эффективные порты, смена схемы, смена порта, `Cookie`, `Authorization`, возврат через промежуточный origin. Существующий тест `exec.rs:907` меняет hostname и порт одновременно и дефект не ловит.
  - Пересылка самого тела между origin остаётся отдельным вопросом безопасности.
  - Риск технически низкий, для совместимости средний.
- Порядок и зависимости: срочно, первым из HTTP-change'ей, до `review-data-http-file-body-size` и до пункта про обрыв HTTP-ответа из `review-data-minor-fixes` (общий `exec.rs`, `execute`, `request_to`); ограниченно параллельно.
- Не проверено: совместимость с IntelliJ; фактическая передача по сети; автоматическое сохранение и пересылка серверных `Set-Cookie`.

### Принятое решение

- Вариант: сравнивать полный origin (`scheme()`, `host_str()`, `port_or_known_default()`) с исходным URL на каждом переходе.
- Почему: закрывает оба дефекта (схема и порт) и сохраняет возврат на исходный origin; это же вариант Codex.
- Что подтвердить мейнтейнеру: что запросы между разными портами и схемами перестанут получать чувствительные заголовки по умолчанию.
