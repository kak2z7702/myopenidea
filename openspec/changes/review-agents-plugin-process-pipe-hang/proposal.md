# Плагин зависает в `process.run`, если программа оставила фоновый процесс на stdout/stderr

Тип — стабильность. Нашли при статическом ревью main; ничего не собирали и не запускали.

## Проблема

1. Плагин вызывает `process.run` или `run-command`. `StoreData::run` в хосте плагинов берёт таймаут `io_timeout()` и токен отмены и вызывает `host.run_process` (`crates/ide-plugin/src/wit_host.rs:2581-2600`; для `run-command` — `run_process_with_options`, там же, строка 2650). Всё это идёт на потоке актора плагина.
2. `PluginApi::run_process_with_options` запускает программу в своей группе процессов (`own_group`), stdout и stderr через пайпы, и заводит два потока, которые читают каждый пайп до EOF (`read_to_end`, затем `io::copy` в sink) (`crates/ide-host/src/plugins/api/mod.rs:3981-4039`).
3. Цикл ожидания опрашивает `try_wait` прямого потомка. Пока потомок жив, цикл проверяет дедлайн и отмену и при срабатывании вызывает `kill_tree` (`mod.rs:4040-4053`).
4. Программа завершается, но оставляет фоновый процесс, который унаследовал stdout или stderr: `ssh` с `ControlPersist`, `cmd &` в скрипте, демон сборки, который не отцепляет stdio. Пайп остаётся открытым.
5. Здесь расходится: после выхода из цикла хост ждёт потоки чтения через `stdout.join()` и `stderr.join()` без всякого ограничения (`mod.rs:4054-4055`). EOF не приходит, `join` не возвращается. Дедлайн и отмену на этом участке уже никто не проверяет, `kill_tree` не вызывается, хотя группа процессов известна.
6. Поток актора плагина застрял внутри host-функции. Колбэк эпохи, который прерывает вызов по дедлайну, срабатывает только в Wasm-коде (`crates/ide-plugin/src/runtime.rs:1424-1433`), поэтому жёсткий дедлайн здесь тоже не помогает. Все следующие вызовы этого плагина (команды, события, вызовы на пути редактирования) стоят в очереди за ним. Вызовы без мягкого дедлайна (`Actor::call` с `wait: None`, `crates/ide-plugin/src/actor.rs:148-161`) висят вместе с ним.

Мы уже решали ту же задачу в `ide-jsonrpc`: там слив пайпов ограничен по времени с комментарием «Bounded: a grandchild may keep the pipes open» (`crates/ide-jsonrpc/src/lib.rs:533`).

Где именно проблема: неограниченный `join` потоков чтения после выхода прямого потомка в `run_process_with_options` (`mod.rs:4054-4055`).

## Что меняем

- Потоки чтения отдают результат через канал. После выхода потомка ждём их через `recv_timeout` до исходного дедлайна и параллельно проверяем `cancel`.
- Если дедлайн истёк или пришла отмена, вызываем `kill_tree` для группы процессов (она уже создана через `own_group`) и возвращаем то, что успели прочитать. Хотим, чтобы плагин получил вывод и код выхода, а не ошибку, если сам процесс завершился вовремя; это решаем в открытых вопросах.
- Добавляем тест на `run_process_with_options` с фоновым внуком.

## Не меняется

- Сигнатуры WIT `process.run` и `run-command`, лимиты `max_output_bytes`, правила обрезки вывода и ошибка при переполнении в `run_captured`.
- Поведение для программ, которые закрывают свои пайпы при выходе.
- Таймаут `io_timeout()` и его продление (`grant_io_error_grace`).

## Критерий проверки

- Юнит-тест хоста (или фикстура плагина): `sh -c 'sleep 60 & echo done'` с таймаутом 2 с. До фикса вызов не возвращается около 60 с, после фикса возвращает `done` в пределах таймаута и фонового `sleep` не остаётся. Тест пока не писали и не гоняли.
- Тот же сценарий с отменой через `CallCancel::cancel_soft` возвращает `Cancelled`.
- Не измеряли.

## Открытые вопросы

- Что вернуть плагину, когда прямой потомок вышел с кодом 0, а пайп держит внук: успех с прочитанным выводом или ошибку таймаута? Склоняемся к успеху: программа своё дело сделала.
- Убивать ли фоновый процесс сразу после выхода потомка или только по дедлайну? `ssh ControlPersist` пользователи как раз хотят сохранить; навскидку безопаснее ждать короткий слив (как `OUTPUT_DRAIN` в `ide-jsonrpc`), а не дедлайн целиком. Не проверяли, как это повлияет на плагины, которые сейчас дожидаются демонов.

## Текст для GitHub issue

Title: Plugin `process.run` can hang past its timeout when the program leaves a background child holding stdout/stderr

### Summary

`PluginApi::run_process_with_options` joins its stdout/stderr reader threads without a bound after the direct child exits. If a grandchild inherited the pipes, the join never returns, the timeout and cancellation are no longer checked, and the plugin's actor thread is stuck. Found by static review; not reproduced.

### Mechanism

1. A plugin calls `process.run` / `run-command`; `StoreData::run` calls `host.run_process` with `io_timeout()` on the plugin's actor thread (`crates/ide-plugin/src/wit_host.rs:2581-2600`, `2650`).
2. The host spawns the program in its own process group with piped stdout/stderr and starts two threads that read each pipe to EOF (`crates/ide-host/src/plugins/api/mod.rs:3981-4039`).
3. The poll loop honours the deadline and the cancellation token only while the direct child is alive (`mod.rs:4040-4053`).
4. The program exits but leaves a background process that inherited stdout or stderr (`ssh` with `ControlPersist`, `cmd &` in a script, a build daemon).
5. `stdout.join()` / `stderr.join()` (`mod.rs:4054-4055`) wait forever: no EOF, no deadline, no cancel check, no `kill_tree`.
6. The epoch-based hard deadline only fires in Wasm code (`crates/ide-plugin/src/runtime.rs:1424-1433`), so it can't interrupt the host function. Every later call to this plugin queues behind it; callers with `wait: None` (`crates/ide-plugin/src/actor.rs:148-161`) hang too.

`ide-jsonrpc` already bounds the same drain ("Bounded: a grandchild may keep the pipes open", `crates/ide-jsonrpc/src/lib.rs:533`).

### Expected vs actual

- Expected: `process.run` returns within its timeout (or on cancel), whatever the program's children do.
- Actual: the call can block indefinitely and freeze the whole plugin.

### Proposed fix

- Send reader results over a channel and wait with `recv_timeout` until the original deadline, checking `cancel` meanwhile.
- On timeout or cancel, `kill_tree` the process group (already created with `own_group`) and return what was read.

### How to verify

- Host unit test (or fixture plugin): run `sh -c 'sleep 60 & echo done'` with a 2 s timeout. Before: the call doesn't return for ~60 s. After: it returns `done` within the timeout and no `sleep` is left.
- Same with `cancel_soft` → `Cancelled`.
- Not measured; the test has not been written yet.

## Решение

- Решение: берём с поправкой
- Приоритет: P1, сложность M
- Что поправить в proposal перед apply:
  - После выхода непосредственного потомка проверять отмену и дедлайн, дочитывать выводы ограниченно, оба `join()` не должны ждать бессрочно.
  - Нужен доступ к уже прочитанному выводу: передача результата только после EOF не позволяет вернуть накопленный хвост. Простое отсоединение заблокированных читателей оставляет утечку потоков.
  - Сохранить контракт `wit/io.wit:235–238` для `run-captured`, неполный результат не выдавать за полный. Не применять безусловный `kill_tree` к уже освобождённому PID.
- Порядок и зависимости: файл `ide-host/plugins/api/mod.rs`, при общем решении `ide-core/cli_process.rs`. Параллельно с обоими изменениями `runtime.rs`. Общие правила дедлайна и отмены согласовать с `review-agents-composer-shell-unbounded`, реализации в разных файлах. Вторая волна.
- Не проверено: реальная частота зависаний.
