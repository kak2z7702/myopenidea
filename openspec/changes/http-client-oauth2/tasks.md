Код начинаем после просмотра спеки Alex. Перед каждым PR проверяем issue 13378 и `main`: не начал ли кто-то то же самое.

## PR 1. Client Credentials

### 1. Конфигурация (crate ide-http)

- [x] 1.1 `Security.Auth` в `EnvFile` и `Environments::auth_configuration(env, id)` со слиянием полей. Проверка: `cargo nextest run -p ide-http env` → тесты на четыре слоя, приватный секрет с публичными полями, `$shared`, выбор папки окружения, мусор в `Security` не ломает переменные.
- [x] 1.2 Разбор полей в `auth.rs`: `Type`, `Grant Type`, `Client Credentials`, `Custom Request Parameters`, `Custom Request Headers`, `Use`. Проверка: тест на каждую строку таблицы ошибок из design.md.
- [x] 1.3 Подстановка внутри значений: переменные окружения и `$env`. Проверка: неизвестная переменная в поле даёт ошибку с её именем.

### 2. Токен

- [x] 2.1 Запрос за токеном. Проверка: тестовый сервер видит `basic`, `in body`, `none`, scope, массив параметров, заголовки; редирект не выполнен; cookies не отправлены; в тексте ошибок нет секрета.
- [x] 2.2 `TokenStore`: срок, половина срока для коротких, один поход на параллельные запросы, отмена. Проверка: тест срока с заданным временем, истёкший токен берётся заново.
- [x] 2.3 `Type: Mock`. Проверка: сети нет.

### 3. Подстановка

- [x] 3.1 `auth::plan` и `RunInput.auth`. Проверка: токен в URL, заголовке, `Basic`, теле, через `@`-переменную и переменную окружения, в `tryGetSubstituted()`; без `$auth.` лишней работы нет.
- [x] 3.2 `http_execute`, `http_execute_stream`, `http_curl`, удаление токена на 401 (crate ide-host). Проверка: `cargo nextest run -p ide-host http` → два запуска подряд дают один запрос за токеном, после 401 следующий запуск берёт новый, cURL без токена даёт ошибку и не ходит в сеть.
- [x] 3.3 `http_run_request`: согласие до похода за токеном. Проверка: отказ → сервер токенов не получил ни одного запроса.

### 4. Сдача

- [x] 4.1 Раздел «OAuth 2.0» в `docs/en/guide/http-client.mdx` и `docs/zh/guide/http-client.mdx`, «Not supported» обновлён; `mcp.mdx` про второй вопрос.
- [x] 4.2 Живая проверка с `oidc-provider` (Keycloak из облака недоступен): Client Credentials, неверный секрет, короткий срок токена.
- [x] 4.3 Полный набор проверок из proposal.md, черновик в `pr-drafts/`. PR только после «да» от Alex. `Closes #13378` не ставим.

## PR 2. Authorization Code

Опирается на PR 15963 (вход в MCP): открываем после его слияния.

- [x] 5.1 Адрес входа, `state`, PKCE (по умолчанию S256, `Plain`, свой verifier, `false`), обмен кода. Проверка: тест с вектором из RFC 7636, приложение B.
- [x] 5.2 Событие `SignIn`, `http_sign_in_answer`, десктопная команда со слушателем, `pnpm gen:bindings`. Проверка: тесты на чужой `state`, иконку вкладки, занятый порт, не-loopback адрес, Stop, 5 минут.
- [ ] 5.3 Ожидание в панели ответа, тексты в `en.json`, `zh.json` и `ru.json`. Проверка: vitest; скриншоты Islands Light и Islands Dark, узкое окно; фокус с клавиатуры.
- [x] 5.4 Refresh token и `$auth.idToken`, `Use ID Token`. Проверка: истёк → один refresh; `invalid_grant` → вход заново; сервер не вернул новый refresh token → остаётся старый.
- [ ] 5.5 Удалённый проект и `--web`. Проверка: интеграционный тест с `openidea-server`; в `--web` понятная ошибка.
- [ ] 5.6 MCP не открывает браузер. Документация, живая проверка с Keycloak, черновик PR.

## PR 3. Password и Device Authorization

- [ ] 6.1 Password. Проверка: `username` и `password` в теле, в ошибках их нет.
- [ ] 6.2 Device Authorization. Проверка: тесты на `authorization_pending`, `slow_down`, `expired_token`, `access_denied`, Stop.
- [ ] 6.3 Код и кнопки в панели ответа, скриншоты, документация, черновик PR.

## PR 4. Удобство

- [ ] 7.1 Действия «Get New Token» и «Clear Tokens», `Acquire Automatically: false`.
- [ ] 7.2 Переход к конфигурации и подсказка имён в `$auth.token("…")`.

## Архив

- [ ] 8.1 Сверить deltas с итогами и вычистить историю до archive. Проверка: `openspec validate http-client-oauth2 --strict` → без ошибок.
