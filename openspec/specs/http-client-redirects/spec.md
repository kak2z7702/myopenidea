# http-client-redirects Specification

## Purpose

Как HTTP-клиент OpenIDEA ведёт себя на редиректах сервера: куда уходят учётные заголовки запроса, чтобы токен не попал на другой адрес из-за ответа третьей стороны.

## Requirements

### Requirement: Учётные заголовки только на тот же origin

HTTP-клиент SHALL отправлять `Authorization`, `Cookie`, `Cookie2`, `WWW-Authenticate` и `Proxy-Authorization` в запрос по адресу редиректа только когда схема, хост и порт этого адреса совпадают с исходным запросом. Порт, не указанный в адресе, равен порту схемы по умолчанию. Остальные заголовки пересылаются при любом редиректе.

#### Scenario: Смена порта на том же хосте

- **WHEN** запрос к `http://localhost:3000/` с `Authorization` получает редирект на `http://localhost:8080/`
- **THEN** запрос на `localhost:8080` уходит без `Authorization`

#### Scenario: Понижение с https на http

- **WHEN** запрос к `https://api.example.com/login` с `Cookie` получает редирект на `http://api.example.com/login`
- **THEN** запрос на `http://api.example.com/login` уходит без `Cookie`

#### Scenario: Тот же origin с портом по умолчанию

- **WHEN** запрос к `https://api.example.com/a` с `Authorization` получает редирект на `https://api.example.com:443/b`
- **THEN** запрос на `/b` уходит с `Authorization`

#### Scenario: Другой хост

- **WHEN** запрос к `https://a.example.com/` с `Authorization` получает редирект на `https://b.example.com/`
- **THEN** запрос на `b.example.com` уходит без `Authorization`, а заголовок `X-Request-Id` из исходного запроса остаётся

### Requirement: Возврат на исходный origin

Когда цепочка редиректов возвращается на origin исходного запроса, HTTP-клиент SHALL снова отправлять учётные заголовки исходного запроса. Совпадение origin проверяется с исходным адресом на каждом переходе, а не с предыдущим.

#### Scenario: Возврат через промежуточный origin

- **WHEN** запрос к `https://a.example.com/` с `Authorization` получает редирект на `https://b.example.com/`, а оттуда на `https://a.example.com/done`
- **THEN** запрос на `b.example.com` уходит без `Authorization`, а запрос на `a.example.com/done` уходит с ним

#### Scenario: Возврат с другой схемой

- **WHEN** в той же цепочке последний редирект ведёт на `http://a.example.com/done`
- **THEN** запрос на `http://a.example.com/done` уходит без `Authorization`
