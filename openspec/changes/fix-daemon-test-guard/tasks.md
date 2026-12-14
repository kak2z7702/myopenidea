## 1. Тестовый guard (crate ide-host)

- [x] 1.1 В `DaemonGuard::drop` отправлять `initialize` и дожидаться ответа перед `shutdown`. Проверка: `cargo nextest run -p ide-host --test integration -E 'test(/^remote_daemon::/)'` → 14 из 14 прошли; через 10 секунд новых процессов `openidea-server --daemon` нет.
- [x] 1.2 Прогнать форматирование и clippy. Проверка: `cargo fmt --all --check` и `cargo clippy -p ide-host --all-targets -- -D warnings` → без ошибок.
