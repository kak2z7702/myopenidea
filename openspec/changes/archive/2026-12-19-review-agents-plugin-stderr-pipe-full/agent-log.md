# Журнал apply: review-agents-plugin-stderr-pipe-full

Рабочий worktree: `.worktrees/rv-plugin-stderr`, ветка `fix/review-plugin-stderr-pipe` (от `upstream/main` 2f09ebf3d).

## Подтверждение на worktree

`review-agents-plugin-memory-limit-per-store` уже в main: `259bfe290 fix(plugin): cap total plugin memory and table growth per store (#10552)`.

Баг на месте, останавливаться без кода не нужно:

- `Runtime::instantiate` создаёт один `MemoryOutputPipe::new(STDERR_CAPACITY)` (256 КиБ) на жизнь экземпляра.
- `drain_stderr` вызывает `self.stderr.contents()` (клон всего буфера) и сдвигает `stderr_seen`; пайп не очищается.
- Хвост для trap берётся из этой же строки: последние четыре непустые строки, без `note:`.
- Поток не ограниченный и не переиспользуемый: данные копятся между вызовами.

Гарантированный trap ровно после 256 КиБ не утверждаем: реакцию гостя на полный пайп в этом прогоне до конца не гоняли. Подтверждённая проблема — неограниченное накопление и клон на каждом drain.

## Фикстура и тест до фикса

`plugins/build.sh crates/ide-plugin/tests/fixtures/misbehave` — собрана команда `stderr` (по умолчанию 4 КиБ в stderr за вызов).

`cargo test -p ide-plugin chatty_stderr_across_calls_stays_bounded -- --nocapture`:

```
thread 'runtime::stderr_pipe_test::chatty_stderr_across_calls_stays_bounded' panicked at crates/ide-plugin/src/stderr_pipe_test.rs:812:9:
assertion `left == right` failed: after call 1 retained stderr is 4096 bytes
  left: 4096
 right: 0
test runtime::stderr_pipe_test::chatty_stderr_across_calls_stays_bounded ... FAILED
```

Буфер после первого вызова не очищается. 100 вызовов до trap в этом прогоне не доводили: тест падает уже на накоплении. Замер задержки не делали.

`panic_trap_still_includes_stderr_detail` до фикса проходил (`boom` в сообщении trap).

## Фикс

`PluginStderr`: запись не упирается в ёмкость lifetime-пайпа; после drain буфер вызова очищается; для trap хранятся последние четыре диагностические строки; в лог уходит не больше 256 КиБ за вызов.

## После фикса

`cargo test -p ide-plugin` → 59 lib + 13 api_compat + 1 check_component + 6 p0_probe, все прошли. `chatty_stderr_across_calls_stays_bounded` проходит: 100 вызовов успешны, retained после каждого вызова 0.

`cargo fmt --all` без ошибок.
`cargo clippy -p ide-plugin --all-targets -- -D warnings` чисто.

Замер задержки после фикса тоже не делали.

Коммит: `056c64a50029be901f50763e1d9420cf559baf85` на `fix/review-plugin-stderr-pipe`. Не пушили, PR не открывали. Лог не коммитили.
