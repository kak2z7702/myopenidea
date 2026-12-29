# Tasks

Ветка `fix/agents-md-failed-write` от `upstream/main` 9dc93f64, коммит c27e9c71. Папку `openspec` в ветку PR не добавляем.

- [x] 1. Тест на неудачную запись. Проверка: `cargo test -p ide-agent --lib memory::tests::` → до правки `a_failed_write_leaves_agents_md_as_it_was` падает, остальные проходят.
- [x] 2. `create_memory` и `promote_memory` пишут через `ide_vfs::save_file`. Проверка: та же команда → 11 passed; новый тест отдельно → 30 из 30.
- [x] 3. Настоящий полный диск (tmpfs, 300 запусков). Проверка: до правки файл испорчен 300 раз, после правки ни разу.
- [x] 4. Весь crate. Проверка: `cargo test -p ide-agent` → 1253 passed; `cargo clippy -p ide-agent --all-targets -- -D warnings` и `cargo fmt --all -- --check` → чисто.
- [ ] 5. Весь workspace, macOS и Windows. В облаке не запускали, это покажет CI. Новый тест собирается только на Unix.
- [x] 6. PR 14686 открыт по слову Алекса, текст в `pr-draft.md`. Перед открытием фикс проверен поверх `upstream/main` 72676bb9: 1253 passed.
