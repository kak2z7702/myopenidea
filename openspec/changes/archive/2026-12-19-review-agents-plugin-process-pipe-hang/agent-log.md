# Журнал apply: review-agents-plugin-process-pipe-hang

Рабочий worktree: `.worktrees/rv-plugin-pipe`, ветка `fix/review-plugin-pipe-hang` (от `upstream/main` 4bf760a84).

## Подтверждение на worktree

Баг на месте, останавливаться без кода не нужно.

- `PluginApi::run_process_with_options` после выхода прямого потомка вызывал `stdout.join()` и `stderr.join()` без ограничения.
- Отмена и дедлайн проверялись только пока прямой потомок жив.
- `try_wait_process` на Unix убивает группу процессов до reap, поэтому внук в той же группе пайп не удерживает. Существующий тест `process_parent_exit_closes_descendant_pipes` (`sleep 60 & echo done`) из‑за этого уже проходил.
- Внук, ушедший в новую сессию (`setsid`), пайп держит: после reap `killpg` уже не находит группу, join не возвращается.

Первая версия теста с `perl -e` внутри `sh -c` ложно прошла за 0.06 с: кавычки сломали скрипт, внук не стартовал. Рабочий сценарий пишет helper-файл на Python.

## Тест до фикса

`cargo test -p ide-host --lib run_process_returns_output_when_descendant_holds_pipe -- --nocapture`:

```
running 1 test

thread 'plugins::api::tests::run_process_returns_output_when_descendant_holds_pipe' (6027737) panicked at crates/ide-host/src/plugins/api/tests.rs:713:23:
run_process hung after the child exited while a descendant held the pipe: Timeout
note: run with `RUST_BACKTRACE=1` environment variable to display a backtrace
test plugins::api::tests::run_process_returns_output_when_descendant_holds_pipe ... FAILED

failures:

failures:
    plugins::api::tests::run_process_returns_output_when_descendant_holds_pipe

test result: FAILED. 0 passed; 1 failed; 0 ignored; 0 measured; 1210 filtered out; finished in 4.19s
```

Тест ограничен `recv_timeout` 4 с, cargo не завис.

## Фикс

В `crates/ide-host/src/plugins/api/mod.rs`:

- Читатели пишут в общий буфер по мере чтения, а не только после EOF.
- После выхода прямого потомка проверяются cancel и дедлайн; слив пайпов ограничен `PIPE_DRAIN` (1 с) и исходным дедлайном.
- Оба join ограничены: читатели останавливаются по флагу, join только если поток уже завершился.
- `run` / `run-command` возвращают уже прочитанный вывод.
- `run-captured` не выдаёт неполный захват за полный: без EOF возвращается ошибка.
- `kill_tree` после reap не вызывается.
- `ide-core/cli_process.rs` не менялся.

## После фикса

`cargo test -p ide-host --lib run_process_returns_output_when_descendant_holds_pipe -- --nocapture`:

```
test plugins::api::tests::run_process_returns_output_when_descendant_holds_pipe ... ok
test result: ok. 1 passed; 0 failed; 0 ignored; 0 measured; 1210 filtered out; finished in 1.36s
```

`cargo test -p ide-host --lib plugins::api` → 51 passed, 1 ignored.

`cargo fmt --all` без ошибок.
`cargo clippy -p ide-host --all-targets -- -D warnings` чисто.

Коммит: `ceba72a2355889cb325522bb500983d66f93a3af` на `fix/review-plugin-pipe-hang`. Не пушили, PR не открывали. Лог не коммитили.
