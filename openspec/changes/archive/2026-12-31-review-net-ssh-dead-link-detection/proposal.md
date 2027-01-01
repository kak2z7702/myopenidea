# Быстрее замечать мёртвое SSH-соединение и не ждать удалённые запросы вечно

Тип — надёжность. Находка статического ревью, severity medium. Время отклика мы вывели из настроек в коде, а не замеряли.

## Проблема

1. Пользователь работает в удалённом окне по SSH. Ноутбук сменил сеть или отвалился VPN, пакеты перестали ходить, FIN/RST не пришёл.
2. Клиент russh настроен так: `inactivity_timeout: None`, `keepalive_interval: 30s`, `keepalive_max: 3` (`crates/ide-ssh/src/session.rs:895-897`). Он шлёт keepalive раз в 30 секунд и рвёт сессию только после трёх пропущенных, то есть примерно через 90–120 секунд.
3. Всё это время каждый `remote_invoke` ждёт `peer.request` без дедлайна. В `invoke_reply` (`src-tauri/src/remote_dev.rs:2133-2151`) таймаут есть только у `agent_entries`, `agent_providers` и у снимков `project_trust_status`, `project_trust_set`, `project_current`. Автодополнение, hover, открытие и сохранение файла висят без обратной связи.
4. Здесь расходится с ожиданием: до двух минут удалённое окно выглядит зависшим вместо «соединение потеряно, переподключаемся». `RemoteConnectionLost` (`remote_dev.rs:1296`) приходит, только когда peer наконец закрылся. Для интерактивных запросов верхней границы нет вообще: если соединение живо, а сервер не отвечает, запрос ждёт бесконечно.
5. Для iroh-соединения (`remote_dev.rs:1171`) RPC идёт через `Peer::connect` без прикладного heartbeat. Как быстро QUIC замечает потерю пути — не проверяли.

Где именно проблема: SSH keepalive настроен на ~2 минуты, а на уровне JSON-RPC нет ни heartbeat, ни дедлайна у интерактивных запросов.

## Что меняем

- Снижаем keepalive до порядка 10 секунд × 3 или добавляем прикладной ping по JSON-RPC peer (например, лёгкий запрос раз в 10 секунд с таймаутом 5 секунд), который при неудаче закрывает peer. Это сразу запускает существующий путь `RemoteConnectionLost`.
- Даём интерактивным командам щедрый дедлайн (например, 60 секунд), по истечении — ошибка «Lost the connection to …» или «… timed out». Долгие команды (поиск, запуск, индексация) отменяются через `RequestId`, их дедлайн не трогаем.

## Не меняется

- Путь переподключения после `RemoteConnectionLost`.
- Таймауты, которые уже есть в `invoke_reply`.
- Долгие и стримящие команды: они не получают общий дедлайн.

## Критерий проверки

- Ручная проверка: подключиться к удалённому хосту, заблокировать трафик правилом файрвола (`pfctl` на macOS или `iptables -j DROP`) и замерить время до `RemoteConnectionLost`. До фикса ожидаем около 90–120 секунд, после — около 15–30. Не измеряли.
- Тест в `src-tauri` или `ide-host`: peer, который перестал отвечать, закрывается heartbeat-ом за заданное время.
- Тест: интерактивная команда при молчащем сервере завершается ошибкой по дедлайну.

## Открытые вопросы

- Какой путь выбрать: keepalive russh (меньше кода, но работает только для SSH) или ping на JSON-RPC (покрывает SSH, iroh, WSL и контейнеры)? Предлагаем ping на JSON-RPC.
- Какие команды считать интерактивными для дедлайна: явный список или наоборот, исключение для долгих? Нужно решение мейнтейнера.
- Не ложные ли срабатывания при коротких провалах сети на мобильном интернете с keepalive 10 секунд — не проверяли.

## Текст для GitHub issue

Title: Remote window takes ~2 minutes to notice a dead SSH link, and interactive remote requests have no timeout

**Summary**

When the network silently drops (no FIN/RST), the SSH client keeps the session for about 90-120 s because of `keepalive_interval: 30s` / `keepalive_max: 3`. Meanwhile every remote request waits on `peer.request` without a deadline, so completion, hover, open and save hang with no feedback until `RemoteConnectionLost` finally arrives. There is no application-level heartbeat on the JSON-RPC peer. Found by static review; timings derived from configuration, not measured.

**Mechanism**

1. The network drops without FIN/RST.
2. russh client config: `inactivity_timeout: None`, `keepalive_interval: Some(30s)`, `keepalive_max: 3` (`crates/ide-ssh/src/session.rs:895-897`), so the session is considered closed only after ~90-120 s.
3. `invoke_reply` (`src-tauri/src/remote_dev.rs:2133-2151`) applies a timeout only to `agent_entries`, `agent_providers` and the trust/project snapshot commands; everything else awaits `peer.request` with no deadline.
4. `RemoteConnectionLost` (`remote_dev.rs:1296`) is emitted only when the peer closes.
5. The iroh RPC peer (`remote_dev.rs:1171`, `Peer::connect`) has no heartbeat either; how fast QUIC detects path loss was not checked.

**Expected vs actual**

- Expected: within ~15-30 s the window shows "connection lost / reconnecting"; interactive requests fail with a clear error after a bounded time.
- Actual (by code reading): the window looks frozen for up to ~2 minutes; interactive requests have no upper bound.

**Proposed fix**

- Lower SSH keepalive (e.g. 10 s x 3), or better, add an application-level ping on the JSON-RPC peer (e.g. every 10 s with a 5 s timeout) that closes the peer on failure; this covers SSH, iroh, WSL and containers.
- Give interactive commands a generous deadline (e.g. 60 s) that fails with "Lost the connection to ...". Long-running commands stay cancellable via `RequestId` and get no global deadline.

**How to verify**

- Connect to a remote host, block traffic with a firewall rule (`pfctl` / `iptables -j DROP`), measure time until `RemoteConnectionLost`. Expected ~90-120 s before the fix (not measured).
- Unit test: a peer that stops answering is closed by the heartbeat within the configured time; an interactive command against a silent server fails by its deadline.

## Решение

- Решение: берём с поправкой, ждёт мейнтейнера (needs-decision: меняются условия разрыва соединения и завершения команд)
- Приоритет: P1, сложность M
- Что поправить в proposal перед apply: взять вариант из «Принятого решения» ниже. Новый RPC-метод потребует проверки совместимости протокола со старыми серверами и OpenSpec delta; при новых пользовательских сообщениях добавить строки в `en.json` и `zh.json`. Риск высокий: новый таймаут может разорвать живое соединение при перегруженном сервере, а таймаут сохранения не гарантирует, что сервер перестал писать.
- Порядок и зависимости: последним в группе, после `review-net-ws-unbounded-queue` и пункта 4 `review-net-minor-fixes` (общие `rpc.rs`, `ServerHandler`, peer). Пересекается по `session.rs` и `remote_dev.rs` с пунктами 1 и 2 `review-net-minor-fixes`. Желательно после `review-core-remote-channel-leak` (`remote_dev.rs:1978–2018`), до введения новых дедлайнов. Решение мейнтейнера запросить сразу.
- Не проверено: блокировка всего окна, точные 90–120 секунд, поведение QUIC, частота сетевых разрывов.

### Принятое решение

- Вариант: прикладной heartbeat с несколькими подряд неудачами и совместимостью со старыми серверами, плюс отдельно дедлайны по явному списку безопасных операций чтения. Сохранения, `doc_edit`, долгие и потоковые операции исключаем, peer после одного пропущенного ответа не закрываем.
- Почему: heartbeat охватывает разные транспорты и зависший сервер, а keepalive 10 секунд × 3 затрагивает все SSH-сессии и даёт ложные разрывы. Это рекомендация Codex.
- Что подтвердить мейнтейнеру: допустимы ли новые условия разрыва по умолчанию, число подряд пропущенных ответов и новый RPC-метод.

## Сверка 2026-12-22

Сверяли с upstream/main 87f5a2882 чтением кода, ничего не запускали. Проблема на месте. Если этот раздел расходится с текстом выше, верен он.

- Настройки прежние: `keepalive_interval` 30 с, `keepalive_max` 3 (`crates/ide-ssh/src/session.rs:983-985`). `invoke_reply` — `src-tauri/src/remote_dev.rs:2740`, дедлайны те же: у `agent_entries`, `agent_providers` и трёх снимков проекта.
- Польза высокая для тех, кто работает по SSH: после сна ноутбука или смены сети окно молчит, пока keepalive не истечёт. Время не замеряли.
- Блокирует решение мейнтейнера: меняются условия разрыва.
