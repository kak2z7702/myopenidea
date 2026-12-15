# Буфер stderr плагина не очищается: каждый вызов копирует до 256 КиБ, а после 256 КиБ запись в stderr ловит trap

Тип — стабильность. Нашли при статическом ревью main; ничего не собирали и не запускали.

## Проблема

1. `Runtime::instantiate` создаёт для экземпляра плагина один `MemoryOutputPipe::new(STDERR_CAPACITY)` на всю его жизнь и отдаёт его WASI как stderr. `STDERR_CAPACITY` = 256 КиБ (`crates/ide-plugin/src/runtime.rs:80`, `1384-1386`).
2. После каждого вызова `Runtime::call` вызывает `drain_stderr` и пишет новое в лог (`runtime.rs:2725-2728`).
3. `drain_stderr` берёт `self.stderr.contents()`, то есть копию всего, что плагин когда-либо писал, и режет её с `stderr_seen` (`runtime.rs:1126-1131`). Пайп при этом никто не очищает.
4. Здесь расходится первое: когда плагин уже много написал в stderr, каждый вызов, включая вызовы на пути редактирования на каждое нажатие (подсветка, автодополнение, hover), копирует до 256 КиБ, чтобы найти пустую разницу.
5. В wasmtime-wasi 51.0.1 (версия из `Cargo.lock`) запись в `MemoryOutputPipe` сверх ёмкости возвращает `StreamError::Trap("write beyond capacity of MemoryOutputPipe")`, а `check_write` на полном буфере отдаёт `StreamError::Closed` (`wasmtime-wasi-51.0.1/src/p2/pipe.rs:99-120`, читали локальный исходник крейта из реестра cargo).
6. Здесь расходится второе: как только плагин за всю жизнь экземпляра напишет около 256 КиБ в stderr (обычный `eprintln!` в цикле или подробный лог), следующая запись ловит trap или ошибку записи. Вызов падает, плагин перезапускается с backoff. Если запись идёт через `check_write`, Rust-гость получает ошибку записи, и `eprintln!` паникует. После перезапуска счётчик начинается заново, и всё повторяется.

Где именно проблема: пайп stderr живёт столько же, сколько экземпляр, и не очищается после `drain_stderr`.

## Что меняем

- Заменяем `MemoryOutputPipe` на свою реализацию `StdoutStream`/`OutputStream`, которая пишет строки в `tracing` по мере поступления и держит маленький кольцевой буфер хвоста для сообщений о trap'ах. Либо пересоздаём пайп после каждого слива, если WASI-контекст это позволяет.
- Добавляем случай в фикстуру `misbehave`.

## Не меняется

- Что плагин видит как stderr (WASI stderr) и что мы пишем в лог IDE (строки stderr с id плагина).
- Текст сообщения о trap'е, в который сейчас подмешивается хвост stderr (если подмешивается).

## Критерий проверки

- Команда фикстуры `misbehave`, которая 100 раз в отдельных вызовах пишет по 4 КиБ через `eprintln!`. До фикса примерно на 64-м вызове ожидаем trap, после фикса все вызовы проходят, а время вызова не растёт. Тест не писали и не гоняли.
- Не измеряли.

## Открытые вопросы

- Через какой путь (`write` или `check_write`) пишет stderr guest-сторона wasi-libc и Rust std, не проверяли. От этого зависит, увидим мы trap или ошибку записи с паникой в гостевом коде; результат для пользователя один — упавший вызов.
- Используется ли сейчас содержимое stderr где-то ещё, кроме лога и `drain_stderr` (например, в `describe_trap`), не проверяли.

## Текст для GitHub issue

Title: Plugin stderr pipe is never cleared: every call copies up to 256 KiB, and the plugin traps after ~256 KiB of stderr

### Summary

Each plugin instance gets one 256 KiB `MemoryOutputPipe` as WASI stderr for its whole life. `drain_stderr` copies the whole buffer after every call and never clears it. Once a plugin has written 256 KiB of stderr in total, further writes fail inside wasmtime-wasi. Found by static review; not reproduced.

### Mechanism

1. `Runtime::instantiate` creates `MemoryOutputPipe::new(STDERR_CAPACITY)` (256 KiB) as stderr (`crates/ide-plugin/src/runtime.rs:80`, `1384-1386`).
2. After every call, `Runtime::call` runs `drain_stderr` (`runtime.rs:2725-2728`).
3. `drain_stderr` takes `self.stderr.contents()` (a copy of everything written so far) and slices from `stderr_seen` (`runtime.rs:1126-1131`). Nothing clears the pipe.
4. After a plugin has logged a lot, every call, including edit-path calls on each keystroke, copies up to 256 KiB to find nothing new.
5. In wasmtime-wasi 51.0.1 (the version in `Cargo.lock`), writing past a `MemoryOutputPipe`'s capacity returns `StreamError::Trap("write beyond capacity of MemoryOutputPipe")`, and `check_write` on a full pipe returns `StreamError::Closed` (`src/p2/pipe.rs:99-120` of the crate).
6. So after ~256 KiB of lifetime stderr the plugin's next write traps or fails (Rust's `eprintln!` panics on a failed write); the call fails and the plugin restarts with backoff, and the cycle repeats.

### Expected vs actual

- Expected: plugins can log to stderr indefinitely; draining costs O(new bytes).
- Actual: per-call O(total bytes) copy, and a crash once the lifetime total reaches 256 KiB.

### Proposed fix

A custom stderr stream that forwards lines to `tracing` as they arrive and keeps only a small tail ring buffer for trap messages; or recreate the pipe after draining.

### How to verify

`misbehave` fixture command that `eprintln!`s 4 KiB in each of 100 separate calls: before, expect a trap around call 64; after, all calls succeed and latency doesn't grow. Not run; not measured.

## Решение

- Решение: берём с поправкой
- Приоритет: P1, сложность M
- Что поправить в proposal перед apply:
  - Подтверждение частичное: `MemoryOutputPipe::contents()` клонирует буфер, `stderr_seen` его не очищает, деградация долгоживущего активно логирующего плагина подтверждается. Гарантированный trap ровно после 256 КиБ не подтверждён, реакция зависит от гостевого кода.
  - Сделать ограниченный повторно используемый поток с очисткой данных после вызова. Сохранить последние четыре диагностические строки для `describe_trap` (`runtime.rs:2736–2741`), ограничить нагрузку на лог.
  - Фикстура: `crates/ide-plugin/tests/fixtures/misbehave/{src/lib.rs,plugin.toml}` и артефакты.
- Порядок и зависимости: после `review-agents-plugin-memory-limit-per-store` (общие `runtime.rs` и фикстура), не параллельно. Вторая волна. Прямого дубля с `review-feat-a-plugin-log-tail-duplicates` и `review-feat-b-plugin-output-full-replace` нет, не объединять.
- Не проверено: гарантированный trap после 256 КиБ.
