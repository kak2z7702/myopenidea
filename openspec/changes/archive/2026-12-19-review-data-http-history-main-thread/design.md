Номера строк указаны по снимку main.

## Как сейчас

1. `http_execute` после ответа в фоне (`spawn_blocking`) вызывает `history.add`: он берёт `History::lock`, сериализует обмен в JSON и пишет файл (`crates/ide-http/src/history.rs`).
2. `http_history`, `http_history_get` и `http_history_clear` (`crates/ide-host/src/ops/http.rs`) объявлены обычными `fn`. В `src-tauri/tests/commands.snap` у всех трёх `sync`, значит Tauri выполняет их на главном потоке.
3. `http_history` вызывает `History::list`, а он ждёт тот же `History::lock`, пока идёт запись. `http_history_clear` берёт тот же мьютекс и удаляет до 100 файлов. `http_history_get` мьютекс не берёт, но читает и разбирает весь файл записи (до десятков мегабайт).
4. Здесь проблема: диск, разбор JSON и ожидание мьютекса идут на главном потоке, окна не перерисовываются. Длительность не измеряли.

Где именно проблема: три синхронные команды делают дисковый ввод-вывод и ждут общий мьютекс на главном потоке. Фикс переводит их в `Async`.

## Решения

### Три команды становятся async и идут через `blocking`

Как `http_environments` в том же файле: берём `Arc<History>` через `host.project(window)?.http_history.clone()` на вызывающем потоке (ошибка «нет проекта» возвращается сразу) и выполняем работу в `blocking(move || ...)`.

- `http_history`: `blocking(move || Ok(history.list()))`.
- `http_history_get`: `blocking(move || history.get(&id))`.
- `http_history_clear`: `blocking(move || history.clear())`.

`trust = trusted` и типы аргументов и результата сохраняем. `blocking` из `ops::mod` берёт `spawn_blocking` на ambient-рантайме, как у соседей по файлу.

### Что с порядком `clear`, `add` и обновления списка

Проверили по коду: после запроса `src/features/http-client/store.ts:173` обновляет историю в памяти, поэтому чтение списка сразу после каждого запроса не подтверждается: список читается при открытии представления и вручную. Все три операции по-прежнему сериализуются на `History::lock` (кроме `get`), поэтому `clear` и параллельный `add` ведут себя как раньше: последний берущий мьютекс выигрывает. Раньше `list`/`clear` на главном потоке ещё и выстраивались между собой; теперь два `clear` подряд тоже идут через мьютекс. Риск низкий и в тест не выносим.

Большой ответ `http_history_get` всё ещё идёт одним IPC-сообщением в webview, это может задержать его. Это отдельный вопрос, здесь не решаем.

### `commands.snap` и общие файлы

`commands.snap` генерируется (`pnpm gen:bindings`), руками не правим. `src-tauri/tests/blocking_commands.rs` общий с двумя соседними change'ами. Три change'а (`review-core-fs-create-file-main-thread`, `review-data-http-history-main-thread`, `review-net-ssh-secret-main-thread`) применяем строго по очереди в одном worktree, каждый отдельным коммитом на своей ветке. Этот идёт вторым, после `review-core-fs-create-file-main-thread`. Начинаем с того, что проверяем: предыдущий закоммичен, `blocking_commands.rs` и `commands.snap` в рабочем дереве чистые.

### Тесты

- `src-tauri/tests/blocking_commands.rs`: три имени в `OFF_MAIN_THREAD`. До фикса тест падает, после проходит. Пишется первым. Отдельный тест на содержимое команд не нужен: логика `History` не меняется, её покрывают тесты `ide-http`.
- `crates/ide-host/tests/integration/rpc.rs:342, 419-421` проверяют те же команды через JSON-RPC и должны проходить без правок.
- Замер `http_history_get` на записи в 16 МБ делать не обязательно, цифр у нас нет. Если делаем, то только как отдельное измерение в описании PR.

## Файлы

- `crates/ide-host/src/ops/http.rs`: три функции.
- `src-tauri/tests/blocking_commands.rs`, `src-tauri/tests/commands.snap` (генератором).
- `crates/ide-http` не меняется.

## Не меняется

- Формат и расположение файлов истории, лимит в 100 записей, порядок записей.
- Типы аргументов и результата, trust.
- `http_execute` и фоновая запись истории.
- Остальные синхронные команды: общий разбор в `review-core-sync-commands-main-thread` (его proposal мы не читали; эти три команды в его списке не значатся, поэтому остаются здесь).

## Deltas

Нет: поведение, видимое снаружи, не меняется, меняется поток выполнения (`skip_specs: true`).

## Риски

- Конфликт в `blocking_commands.rs` и `commands.snap` с соседними change'ами, если применять не по очереди.
- `get` на огромной записи теперь занимает поток пула; на скорость ответа пользователю это не влияет, но параллельный `get` нескольких записей займёт несколько потоков. Лимита нет и сейчас.
