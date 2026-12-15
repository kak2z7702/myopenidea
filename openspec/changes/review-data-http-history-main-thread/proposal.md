# Убрать чтение истории HTTP-клиента с главного потока

Тип — производительность (подвисание UI). Severity по ревью — medium.

## Проблема

Нашли при статическом ревью снимка `main`. Путь по коду подтверждён, длительность подвисания не замеряли.

1. Запрос в HTTP-клиенте вернул ответ в 16 МБ (`MAX_BODY`, `crates/ide-http/src/exec.rs:20`) или отправил большое текстовое тело (см. `review-data-http-file-body-size`). `http_execute` в `spawn_blocking` вызывает `history.add` (`crates/ide-host/src/ops/http.rs:71-77`). Тот берёт `History::lock`, сериализует обмен в JSON и пишет файл (`crates/ide-http/src/history.rs:85-98`).
2. UI обновляет список истории (`http_history`) или пользователь открывает запись (`http_history_get`). Обе команды синхронные (`ops/http.rs:81-94`), значит Tauri выполняет их на главном потоке. В `OFF_MAIN_THREAD` (`src-tauri/tests/blocking_commands.rs`) их нет.
3. Здесь расходится: `http_history` вызывает `History::list`, а тот ждёт тот же `History::lock`, пока фоновая запись не закончится (`history.rs:74-77`). `http_history_get` читает и разбирает весь файл записи, это десятки мегабайт (`history.rs:79-82`). `http_history_clear` удаляет до 100 файлов (`history.rs:106-117`).
4. Окно замирает на время диска и разбора JSON.

Где именно проблема: три синхронные команды делают дисковый ввод-вывод и ждут общий мьютекс на главном потоке.

## Что меняем

Делаем `http_history`, `http_history_get` и `http_history_clear` асинхронными и выполняем их через `blocking(...)`, как уже сделано в `http_environments` (`ops/http.rs:16-21`). Добавляем все три в `OFF_MAIN_THREAD`.

## Не меняется

- Формат и расположение файлов истории, лимит в 100 записей, порядок записей.
- Типы аргументов и результата команд.

## Критерий проверки

- Три имени в `src-tauri/tests/blocking_commands.rs`: тест падает до фикса и проходит после.
- По желанию — замер `http_history_get` на записи в 16 МБ. Не замеряли.

## Открытые вопросы

- Параллельно идёт change `review-core-sync-commands-main-thread` про синхронные команды на главном потоке. Его proposal мы не читали. Возможно, эти три команды стоит включить туда.

## Текст для GitHub issue

Title: HTTP Client: history commands read and parse history files on the main thread

**Summary**

`http_history`, `http_history_get` and `http_history_clear` are sync commands, so Tauri runs them on the main thread. They do disk I/O, parse JSON entries of up to tens of MB, and `http_history` waits on the same mutex the background `history.add` holds while writing a large exchange. Confirmed by static review; freeze duration not measured.

**Mechanism**

1. A request returns a large response (up to `MAX_BODY` = 16 MiB, `crates/ide-http/src/exec.rs:20`). `http_execute` spawns `history.add` (`crates/ide-host/src/ops/http.rs:71-77`), which takes `History::lock`, serialises and writes the exchange (`crates/ide-http/src/history.rs:85-98`).
2. The UI refreshes the list (`http_history`) or opens an entry (`http_history_get`). Both are sync commands (`ops/http.rs:81-94`) and are not in `OFF_MAIN_THREAD` (`src-tauri/tests/blocking_commands.rs`).
3. `History::list` blocks on `History::lock` until the write finishes (`history.rs:74-77`); `get` reads and parses the whole entry file (`history.rs:79-82`); `clear` deletes up to 100 files (`history.rs:106-117`).
4. The window freezes for the duration.

**Expected vs actual**

- Expected: history commands never block the main thread.
- Actual: the main thread waits on disk I/O, JSON parsing and a mutex held by a background write.

**Proposed fix**

Make the three commands `async` and run them through `blocking(...)` like `http_environments` (`ops/http.rs:16-21`); add them to `OFF_MAIN_THREAD`.

**How to verify**

Add the three names to `src-tauri/tests/blocking_commands.rs` (fails before the fix). Optionally time `http_history_get` on a 16 MB entry. Not measured.

## Решение

- Решение: берём
- Приоритет: P0, сложность S
- Что поправить в proposal перед apply:
  - Все три команды (`list`, `get`, `clear`) синхронны (`commands.snap:460–462`). Перевести на `async` + `blocking`, `trust = trusted` сохранить. `list` и `clear` берут общий mutex с `add`, `get` читает без mutex.
  - Уточнить: после выполнения запроса `store.ts:173` обновляет историю в памяти, поэтому конкурентное чтение после каждого запроса не подтверждается; список обновляется при открытии представления и вручную.
  - Учесть порядок конкурентных `clear`, `add` и обновления списка. Риск низкий.
- Порядок и зависимости: первая очередь, параллельно с `review-data-db-split-main-thread`; согласовать `blocking_commands.rs` и `commands.snap` с ним и с `review-core-sync-commands-main-thread` (там нет трёх команд истории). Раньше `review-data-http-file-body-size`; общий `ops/http.rs`, но разные функции.
- Не проверено: длительность зависания; большой IPC-ответ всё ещё может задержать webview.
