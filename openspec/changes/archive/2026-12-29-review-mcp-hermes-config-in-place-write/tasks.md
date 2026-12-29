# Tasks

Ветка `fix/hermes-config-failed-write` от `upstream/main` 2b2847d3, коммит 0d115945. Папку `openspec` в ветку PR не добавляем.

- [x] 1. Два теста. Проверка: `cargo test -p ide-agent --lib hermes_config` → до правки оба падают, после проходят 30 из 30.
- [x] 2. Запись через `ide_vfs::save_file`, ошибка чтения не подменяется пустым файлом.
- [x] 3. Настоящий полный диск (tmpfs, 300 запусков): до правки обрезан 300 раз, после ни разу.
- [x] 4. Весь crate. Проверка: `cargo test -p ide-agent` → 1257 passed; `cargo clippy -p ide-agent --all-targets -- -D warnings` и `cargo fmt --all -- --check` → чисто.
- [x] 5. Патч PR 14686 ложится поверх без конфликта, вместе `cargo test -p ide-agent --lib memory::tests` → 13 passed.
- [x] 6. PR 14759 слит. На macOS мейнтейнер нашёл падение нового теста (сам фикс не менялся) и поправил тест в PR 14871. На его main оба теста на Linux проходят. Windows отдельно не проверяли.
- [x] 7. PR 14759 открыт по слову Алекса, текст в `pr-draft.md`. Перед открытием main не ушёл, чужих похожих PR нет.
