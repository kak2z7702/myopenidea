# Ограничить очередь WebSocket-сессии и замечать молчащего клиента

Тип — надёжность (рост памяти на сервере). Находка статического ревью, severity medium. Объединяет находки 06-4 и 12-5 двух ревьюеров. Мы читали код main, ничего не запускали и рост памяти не измеряли.

## Проблема

1. Браузерный клиент подключается к `openidea-server --web`. `serve_ws_session` (`crates/ide-host/src/web_server/mod.rs:849-893`) заводит для сессии очередь `mpsc::unbounded_channel` и подписывает её на события окна через хаб (`subscribe`, `emit`, `mod.rs:149-200`).
2. Связь с клиентом становится полуоткрытой: ноутбук уснул, сменился Wi-Fi, NAT или прокси держит сокет, но FIN/RST до сервера не доходит.
3. Задача-писатель застревает в `ws_tx.send(...).await`, как только заполнился буфер отправки TCP. Таймаута на отправку нет.
4. Пинг каждые 25 секунд (`WS_PING_INTERVAL`, `mod.rs:44`) стоит в том же `select!`, что и застрявшая отправка, поэтому тоже не уходит. Ответные `Pong` сервер и так не учитывает: читающий цикл их пропускает (`mod.rs:908`), дедлайна нет.
5. Читающий цикл ждёт в `ws_rx.next()`, ему ничего не приходит, ошибки тоже нет.
6. Хаб продолжает класть в неограниченную очередь каждое событие окна: вывод терминала и консоли запуска, `FsChanged`, `Diagnostics`, данные каналов, прогресс индексации.
7. Здесь расходится: очередь растёт, пока ОС не сдастся на ретрансмитах TCP (порядка 15 минут на настройках Linux по умолчанию), а с прокси, который держит сокет живым, может не сдаться вовсе. При активном терминале или выводе сборки это сотни мегабайт сообщений в процессе сервера. Оценка, не измеряли.

Комментарий у очереди говорит «Unbounded like the stdio transport's writer». При этом у транспорта демона защита есть: `Peer::connect_bounded` с лимитом слотов и таймаутом записи 10 секунд, после которых медленный клиент отключается (`crates/ide-host/src/rpc.rs:375`, `crates/ide-jsonrpc/src/lib.rs:297-315,391-401`).

Та же дыра в режиме `--stdio`: `rpc::serve` использует `Peer::connect` без лимита и без таймаута записи (`crates/ide-host/src/rpc.rs:326`). Этот режим работает и для `--attach` на не-Unix хостах (`crates/ide-host/src/bin/server.rs:259`).

Где именно проблема: у WebSocket-сессии и у `--stdio` нет ни лимита на очередь исходящих сообщений, ни таймаута записи, ни проверки, что клиент ещё отвечает.

## Что меняем

- Оборачиваем `ws_tx.send` в таймаут, как `Framing::write` в `ide-jsonrpc`, и закрываем сессию, когда он истёк.
- Запоминаем время последнего кадра от клиента (любого: `Pong`, `ClientMessage::Ping`, текст). Если за 2–3 интервала пинга ничего не пришло, закрываем сессию и отписываем её от хаба.
- Ограничиваем очередь по байтам или числу сообщений. При переполнении отключаем клиента, а не выбрасываем отдельные события: клиент переподключится через `Hello` и получит актуальное состояние. Так же делает `connect_bounded`.
- В `rpc::serve` используем `Peer::connect_bounded` вместо `Peer::connect`.

## Не меняется

- Протокол WebSocket-сессии: сообщения `Hello`, `Superseded`, `Ping`/`Pong`, формат событий.
- Порядок событий: отдельные события не выбрасываем, только отключаем сессию целиком.
- Транспорт демона (`connect_bounded` уже есть).

## Критерий проверки

- Интеграционный тест: WebSocket-клиент подключается, шлёт `Hello`, перестаёт читать сокет, но не закрывает его. Сервер эмитит много событий в окно (например, 100 000). Проверяем, что сессия закрылась и подписка снята в пределах дедлайна.
- Тест на `--stdio`: клиент перестал читать, сервер отключил его по таймауту записи.
- Рост памяти до и после не измеряли.

## Открытые вопросы

- Какие значения взять: таймаут записи 10 секунд как у демона, лимит очереди в байтах как `SLOT_BYTES` в `ide-jsonrpc`? Предлагаем взять те же, что у демона.
- В `--stdio` сервер сидит за `sshd`. Как быстро при полуоткрытом TCP заполняется pipe между сервером и `sshd` и не спасает ли уже сам `sshd` — не проверяли.
- Как браузерный клиент сейчас переподключается после закрытия сессии сервером и не теряет ли он состояние терминалов — не проверяли.

## Текст для GitHub issue

Title: Web server WebSocket session buffers events without limit and never detects a silent client

**Summary**

`openidea-server --web` queues every outbound message for a WebSocket session in an unbounded channel, writes without a timeout, and never checks that pings are answered. If a client goes half-open (laptop sleep, network switch, a proxy keeping the socket alive), the writer stalls and the queue grows with every terminal / run / diagnostics event until the OS gives up on the TCP connection, or indefinitely. The `--stdio` transport has the same gap. Found by static review; memory growth not measured.

**Mechanism**

1. `serve_ws_session` (`crates/ide-host/src/web_server/mod.rs:849-893`) creates `mpsc::unbounded_channel::<ServerMessage>()` and subscribes it to the window's events (`WebEventHub::subscribe` / `emit`, `mod.rs:149-200`).
2. The client stops reading without closing TCP.
3. The writer task blocks in `ws_tx.send(...).await` once the TCP send buffer is full; there is no timeout.
4. The 25 s ping (`WS_PING_INTERVAL`, `mod.rs:44`) is in the same `select!`, so it stops too; received `Pong`s are ignored by the read loop (`mod.rs:908`), with no deadline.
5. The read loop waits in `ws_rx.next()` forever.
6. The hub keeps pushing every event of the window into the unbounded queue.
7. `--stdio` mode (`crates/ide-host/src/rpc.rs:326`, also used for `--attach` on non-Unix, `bin/server.rs:259`) uses `Peer::connect`: unbounded queue, no write timeout.

The daemon transport already handles this: `Peer::connect_bounded` with a slot limit and a 10 s write timeout that disconnects a slow client (`crates/ide-host/src/rpc.rs:375`, `crates/ide-jsonrpc/src/lib.rs:297-315,391-401`). The comment on the WS queue ("Unbounded like the stdio transport's writer") predates or overlooks that.

**Expected vs actual**

- Expected: a client that stops reading is disconnected within a bounded time and its queued messages are released; it reconnects and resyncs.
- Actual (by code reading): memory grows with event traffic for as long as the socket stays half-open (around 15 minutes of retransmissions with Linux defaults, or indefinitely behind some proxies).

**Proposed fix**

- Wrap `ws_tx.send` in a timeout (as `Framing::write` does) and close the session on expiry.
- Track the last frame received from the client (any frame, including `Pong` and `ClientMessage::Ping`); close the session if nothing arrives within 2-3 ping intervals.
- Bound the queue by bytes or messages; on overflow, disconnect the client rather than drop individual events (the `Hello`/`Superseded` reconnect path already exists).
- Use `Peer::connect_bounded` in `rpc::serve`.

**How to verify**

- Integration test: a WS client connects, sends `Hello`, stops reading without closing; emit ~100,000 events to its window; assert the session is closed and unsubscribed within the deadline.
- Same for `--stdio`: a client that stops reading is disconnected by the write timeout.
- Not measured.

## Решение

- Решение: берём с поправкой
- Приоритет: P1, сложность M
- Что поправить в proposal перед apply:
  - Ограничить очередь по байтам, охватить события, ответы и каналы. Переполнение завершает обе задачи, снимает подписку и отменяет запросы. Ограничить также Ping и Close.
  - У демона таймаут действует на отсутствие прогресса записи, поэтому буквальный общий таймаут на большое WS-сообщение рискован.
  - Сохранить `Superseded`. `webBridge.ts:414–455,495–520` переподключается, но не гарантирует восстановление пропущенного вывода терминалов.
  - Замена `Peer::connect` внутри `serve_scoped` заденет мобильный транспорт (`src-tauri/src/mobile.rs:225`), поэтому изменение ограничить stdio явно.
  - Агрессивную политику отключения активных медленных клиентов вынести в `needs-decision`, если она меняет штатное поведение.
  - Риск средний.
- Порядок и зависимости: после секретов и SFTP, до пункта 4 `review-net-minor-fixes` и до heartbeat из `review-net-ssh-dead-link-detection` (общие `rpc.rs`, жизненный цикл `ServerHandler` и peer). `review-core-remote-diagnostics-coalescing` дополняет этот change, нужны оба. `review-core-minor-fixes` правит тот же `web_server/mod.rs`, но другие функции, можно параллельно. Согласовать очереди и обработчики с `review-lsp-hung-server-unbounded-queue` (общий `ide-jsonrpc`).
- Не проверено: рост RSS, 15 минут TCP-ретрансмитов, влияние sshd, полнота восстановления терминалов.
