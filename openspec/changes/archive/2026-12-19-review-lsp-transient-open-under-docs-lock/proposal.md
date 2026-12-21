# Не сериализовать до 300 файлов в didOpen под глобальным замком документов

Тип — производительность. Нашли при статическом ревью main. Границы замка подтверждены в коде, длину подвисания мы не измеряли.

## Проблема

1. Пользователь запускает Find Usages по проекту (или rename, call hierarchy — всё, что идёт через `widened`, `crates/ide-lsp/src/scope.rs:121`). `open_transient` (`scope.rs:427-486`) на блокирующем потоке читает до `MAX_CANDIDATES` = 300 файлов-кандидатов, каждый до `MAX_CANDIDATE_BYTES` = 1 МиБ (`scope.rs:26`, `scope.rs:31`). Эта часть сделана правильно.
2. Вернувшись в async-задачу, `open_transient` берёт `self.docs.lock()` (`scope.rs:463`) и держит его на весь цикл по файлам.
3. Для каждого файла под замком: перебирает все открытые документы (`docs.values().any(...)`), зовёт `languages.detect`, собирает `json!` с текстом файла и вызывает `peer.notify("textDocument/didOpen", …)` (`scope.rs:479`).
4. `Peer::notify` (`crates/ide-jsonrpc/src/lib.rs:829-836`) делает `serde_json::to_value(params)` — это глубокая копия всего `Value` с текстом. Затем `send_value` (`lib.rs:288-295`) синхронно делает `serde_json::to_vec` с экранированием всего текста и только потом кладёт сообщение в очередь.
5. Здесь расходится: в худшем случае это около 300 МБ копирования и JSON-экранирования, и всё под замком `docs`. Каждое нажатие (`sync_change` берёт тот же замок), каждый поиск документа в `publishDiagnostics` и все остальные запросы LSP по любому документу ждут, пока цикл не закончится. Пользователь видит, что набор текста замирает на время открытия файлов поиска. Комментарий на `crates/ide-lsp/src/lib.rs:217-219` показывает, что в проекте медленные отправки уже стараются выносить из-под этого замка.

Где именно проблема: подготовка и сериализация `didOpen` выполняются внутри критической секции `docs`, хотя атомарной с пользовательским `didOpen` должна быть только регистрация владельца.

## Что меняем

- Под замком оставляем только решение, какие файлы открывать, и вызов `hold_transient` — именно это должно быть атомарно с пользовательским `didOpen`.
- Параметры `didOpen` собираем и сериализуем вне замка: либо переносим сборку JSON в шаг `spawn_blocking`, где читаются файлы, либо собираем список `(uri, language, text)` и отправляем после отпускания замка.
- Если порядок относительно одновременного пользовательского `didOpen` того же файла важен, вместо глобального замка держим отметку на путь. Детали — при взятии в работу.

## Не меняется

- Лимиты `MAX_CANDIDATES` и `MAX_CANDIDATE_BYTES`.
- Набор файлов, которые открываются для поиска, и закрытие их через `TransientFiles::drop`.
- Порядок сообщений серверу: `didOpen` файла уходит раньше, чем запрос поиска, которому он нужен.

## Критерий проверки

Один из двух вариантов, оба не делали:

- тест на mock-сервере: расширенный поиск ссылок с 300 кандидатами по 1 МиБ, и одновременно замер задержки `did_change` на другом документе до и после;
- `pnpm perf`, задержка набора во время Find Usages на большом TypeScript-фикстуре.

## Открытые вопросы

- Не меряли, сколько реально длится подвисание: на типичных проектах кандидаты меньше 1 МиБ, и худший случай может быть редким.
- Нужен ли порядок между `didOpen` из поиска и пользовательским `didOpen` после переноса отправки за замок? `hold_transient` и `take_transient` уже разруливают владение, но сам порядок на проводе не проверяли.
- Заодно стоит убрать лишнюю копию в `Peer::notify` (`to_value` от уже готового `Value`), но это общий код `ide-jsonrpc`; выносим отдельно?

## Текст для GitHub issue

Title: LSP: references search holds the global docs lock while serialising up to 300 files into didOpen

**Summary**

During a project-wide Find Usages, `open_transient` builds and serialises a `textDocument/didOpen` for up to 300 candidate files (up to 1 MiB each) while holding the global `docs` lock. Every keystroke and every other LSP operation waits for it. The lock scope is confirmed in code; the stall length was not measured.

**Mechanism**

1. Find Usages (or rename / call hierarchy through `widened`, `crates/ide-lsp/src/scope.rs:121`) calls `open_transient` (`scope.rs:427-486`). It reads up to `MAX_CANDIDATES` = 300 files of up to `MAX_CANDIDATE_BYTES` = 1 MiB (`scope.rs:26`, `scope.rs:31`) on a blocking thread. That part is fine.
2. Back on the async task it takes `self.docs.lock()` (`scope.rs:463`) and holds it for the whole loop.
3. For each file, under the lock: scans all open documents, runs `languages.detect`, builds a `json!` value with the file text and calls `peer.notify("textDocument/didOpen", …)` (`scope.rs:479`).
4. `Peer::notify` (`crates/ide-jsonrpc/src/lib.rs:829-836`) deep-copies the params with `serde_json::to_value`, and `send_value` (`lib.rs:288-295`) runs `serde_json::to_vec` (escaping the whole text) synchronously before enqueueing.
5. Worst case this is around 300 MB of copying and JSON escaping under the `docs` lock. `sync_change` needs the same lock, so typing freezes for the duration. The comment at `crates/ide-lsp/src/lib.rs:217-219` shows the project already keeps slow sends outside this lock elsewhere.

**Expected vs actual**

- Expected: a usages search does not block typing or other LSP requests.
- Actual: the open phase of the search holds the global lock while doing all the heavy work.

**Proposed fix**

- Under the lock, only decide which files to open and call `hold_transient` (the part that must be atomic with a user `didOpen`).
- Build and serialise the `didOpen` params outside the lock: either in the existing `spawn_blocking` read step, or collect `(uri, language, text)` and send after releasing the lock.
- If ordering with a concurrent user `didOpen` matters, use a per-path marker rather than the global lock.

**How to verify**

Either a mock-server test that runs a widened references search over 300 × 1 MiB candidates while measuring `did_change` latency on another document, or `pnpm perf` typing latency during Find Usages on a large TypeScript fixture. Not measured yet.

## Решение

- Решение: берём с поправкой; сливаем в него пункт 2 (release_transient) из review-lsp-minor-fixes
- Приоритет: P1, сложность M
- Что поправить в proposal перед apply: просто отправить после отпускания `docs` нельзя: user_did_open (:579) забирает временное владение и шлёт didClose, затем пользовательский didOpen, и отложенный временный didOpen нарушит порядок. Готовить сериализованные сообщения ограниченными пачками вне замка; под `docs` для каждого файла повторно проверять открытие и поколение, регистрировать владение и ставить готовое сообщение в очередь без ожидания. Учесть hold_locked (:560), Razor и отмену. Полная остановка UI не доказана, формулировку смягчить.
- Порядок и зависимости: после minor №2 (слит сюда), до review-lsp-hung-server-unbounded-queue; согласовать API очереди. Общие файлы: ide-lsp/src/{scope,server,lib}.rs, ide-jsonrpc/src/lib.rs. Не ждать свободного места JSON-RPC под `docs`. Риск средне-высокий.
- Не проверено: реальные задержки; предел 300 файлов по 1 МиБ реален для расширенного поиска, но по задержкам не измеряли.
