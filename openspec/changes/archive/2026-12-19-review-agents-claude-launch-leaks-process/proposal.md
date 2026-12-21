# Claude Code shim оставляет живой процесс `claude`, если `initialize` не прошёл

Тип — исправление ошибки. Нашли при статическом ревью main; ничего не собирали и не запускали.

## Проблема

1. Клиент шлёт shim'у `session/new`. Shim создаёт сессию и вызывает `session.ensure()`, а тот `launch()` (`crates/ide-agent/src/native/claude/mod.rs:551-558`, `842`, `851`).
2. `launch` запускает `claude` через `cli.launch`. Процесс убивают только через токен `io.kill`: его слушает задача, которая при отмене вызывает `kill_tree_of` (`crates/ide-agent/src/native/claude/cli.rs:128-141`). Сам `Child` живёт в этой задаче.
3. `launch` создаёт `Proc` (в нём `tx` канала в stdin) и две задачи: писатель stdin держит `rx`, читатель stdout держит `reader_proc: Arc<Proc>` (`mod.rs:898-952`).
4. `launch` шлёт `initialize` через `proc.control` (`mod.rs:955`). `control` возвращает `Err`, если CLI ответил ошибкой или не ответил за `CONTROL_TIMEOUT` = 60 с (`mod.rs:38`, `340-347`).
5. Здесь расходится: ветка `Err(e) => return Err(e)` (`mod.rs:962`) не отменяет `io.kill` и не вызывает `proc.end()`. `proc` ещё не записан в `st.proc` — это происходит только после успешного `initialize` (`mod.rs:969`).
6. `start_error` убирает сессию из карты (`mod.rs:713-721`). `Drop for Session` смотрит в `st.proc`, видит `None` и никого не убивает (`mod.rs:799-806`).
7. Читатель stdout держит `Arc<Proc>`, значит `tx` жив, писатель не получает `None` от `rx.recv()` и не закрывает stdin. `claude -p --input-format stream-json` ждёт stdin бесконечно. Процесс и обе задачи живут до выхода из IDE. Каждая повторная попытка пользователя добавляет ещё один такой процесс.

Где именно проблема: ранний возврат при ошибке `initialize` в `Session::launch` (`mod.rs:962`) не гасит запущенный процесс.

## Что меняем

- В `launch` после успешного `cli.launch` ставим guard: при выходе из функции без успеха он вызывает `io.kill.cancel()` и `proc.end()`. На успешном пути guard снимаем.
- Ветка с повторным запуском без bypass (`refused_root`, `mod.rs:957-961`) тоже идёт через guard: старый процесс гасим до нового запуска.
- Добавляем юнит-тест с фейковым `Cli`.

## Не меняется

- Протокол с CLI, `CONTROL_TIMEOUT`, текст ошибок, которые видит пользователь (`start_error`).
- Поведение успешного запуска и `Drop for Session` для запущенных сессий.

## Критерий проверки

- Юнит-тест: фейковый `Cli`, чей stdout не отвечает на `initialize` (или отвечает `subtype: "error"`). После того как `launch` вернул `Err`, токен `kill` отменён, а задачи писателя и читателя завершились. Тест пока не писали.
- Не измеряли.

## Открытые вопросы

- В ветке `refused_root` CLI, скорее всего, уже вышел сам, но мы не проверяли, всегда ли. Guard в любом случае безопасен.
- Ожидание 60 с на `initialize` само по себе долгое для старта задачи, но это отдельный вопрос, здесь его не трогаем.

## Текст для GitHub issue

Title: Claude Code shim leaks a live `claude` process when the initialize handshake fails or times out

### Summary

If `initialize` fails inside `Session::launch`, the shim returns the error without cancelling the process's kill token. The session is dropped, but nothing kills `claude`, and its stdin is never closed, so it waits forever. Found by static review; not reproduced.

### Mechanism

1. `session/new` calls `session.ensure()` → `launch()` (`crates/ide-agent/src/native/claude/mod.rs:551-558`, `842`, `851`).
2. `launch` starts `claude` via `cli.launch`; the process is killed only when `io.kill` is cancelled (`crates/ide-agent/src/native/claude/cli.rs:128-141`).
3. It creates `Proc` (owns the stdin `tx`) and spawns a stdin writer (owns `rx`) and a stdout reader (owns `Arc<Proc>`) (`mod.rs:898-952`).
4. It sends `initialize` via `proc.control` (`mod.rs:955`), which fails on an error response or after `CONTROL_TIMEOUT` (60 s) (`mod.rs:38`, `340-347`).
5. `Err(e) => return Err(e)` (`mod.rs:962`) neither cancels `io.kill` nor calls `proc.end()`; `proc` is only stored in `st.proc` after success (`mod.rs:969`).
6. `start_error` removes the session (`mod.rs:713-721`); `Drop for Session` finds `st.proc == None` and kills nothing (`mod.rs:799-806`).
7. The reader keeps `Arc<Proc>` alive, so `tx` is never dropped and stdin is never closed. `claude` keeps running until the IDE exits; every retry adds another one.

### Expected vs actual

- Expected: a failed launch leaves no `claude` process behind.
- Actual: one orphaned `claude` process (plus two tasks) per failed attempt.

### Proposed fix

A guard created right after `cli.launch` succeeds that calls `io.kill.cancel()` and `proc.end()` unless disarmed on the success path. Route the `refused_root` retry through it too.

### How to verify

Unit test with a fake `Cli` whose stdout never answers `initialize` (or answers `subtype: "error"`): after `launch` returns `Err`, its kill token is cancelled. Not run; not measured.

## Решение

- Решение: берём
- Приоритет: P1, сложность S
- Что поправить в proposal перед apply: guard снимать после передачи владения в `st.proc`. Перед рекурсивным повтором `refused_root` guard уничтожать явно, иначе он живёт всё время повторного запуска.
- Порядок и зависимости: первым в `ide-agent/native/claude/mod.rs`, потом `review-agents-minor-fixes` пункт 1 (чтение stdout), один блок кода. С `review-agents-claude-version-probe` можно параллельно (другая функция, `Shim::version`), интегрировать после guard. Первая волна.
- Не проверено: зависание конкретной версии Claude CLI без ответа.
