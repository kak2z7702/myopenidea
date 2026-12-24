# Задачи

Crate: `ide-db`, один файл `crates/ide-db/src/conn.rs`. Сначала прочитать `design.md`.

Любой `cargo clippy`, `nextest`, `test` — под блокировкой `heavy-build` на доске `/Users/alex/GolandProjects/myopenidea/.agents-2026-12-22.md` (после полуночи — файл с новой датой): дождаться, пока чужой `lock` снят, дописать через `>>` строку `HH:MM | hex-blob-apply | lock | heavy-build (что запускаю)`, после — `unlock`. Замеры тоже под блокировкой, иначе чужая сборка испортит числа. Не коммитить без просьбы координатора, не пушить, PR не открывать.

## 1. Подготовка

- [x] 1.1 Из `/Users/alex/GolandProjects/myopenidea`: `git fetch upstream && git worktree add --no-track -b fix/hex-blob-encoding .worktrees/hex-blob-encoding upstream/main`. Проверка: `git -C .worktrees/hex-blob-encoding branch --show-current` → `fix/hex-blob-encoding`. Записать `start` на доску.
- [x] 1.2 Проверка: `grep -n 'format!("{b:02X}")' crates/ide-db/src/conn.rs` → одно совпадение, в `hex`. Нет — остановиться и сообщить координатору.

## 2. Тест и замер до правки

Упасть до правки здесь нечему: результат верный, он медленный. Вместо падающего теста — охранный тест и замер.

- [x] 2.1 В модуль `tests` добавить `hex_by_format` (копия нынешнего тела `hex`) и тест `hex_writes_two_upper_case_digits_per_byte`: пустой вход даёт `0x`; `[0x00, 0x0A, 0xFF]` даёт `0x000AFF`; для всех байтов `0..=255` результат равен `hex_by_format`. Проверка: `cargo nextest run -p ide-db hex_writes_two` → проходит до правки.
- [x] 2.2 Замер `hex_benchmark` с `#[ignore = "run for before/after measurements"]`: 1 МиБ повторяющихся `0..=255`, 20 прогонов, медиана для `hex_by_format` и `hex`, `std::hint::black_box` на входе и выходе. Там же страница: SQLite во временном файле (образец — `read_only_execution_refuses_writes_and_leaves_the_pool_usable`), таблица с 500 строками `randomblob(100000)`, медиана пяти `pool.execute("SELECT b FROM t", 500, &cancel)`. Печатать миллисекунды. Проверка: `cargo test -p ide-db --release hex_benchmark --lib -- --ignored --nocapture | tee /tmp/hex-before.txt` → числа есть, `hex` и `hex_by_format` примерно равны.

## 3. Правка

- [x] 3.1 Заменить тело `hex` по design. Проверка: `cargo nextest run -p ide-db -E 'test(hex) | test(cap) | test(bytes)'` → проходят.
- [x] 3.2 Замер после. Проверка: та же команда, что в 2.2, с `tee /tmp/hex-after.txt`, три прогона → медианы записать в отчёт.

Точка остановки: страница ускорилась меньше чем вдвое — остановиться и показать числа координатору.

## 4. Итоговые проверки

- [x] 4.1 Проверка: `cargo fmt --all --check` → без вывода.
- [x] 4.2 Проверка: `cargo clippy -p ide-db --all-targets -- -D warnings` → без предупреждений.
- [x] 4.3 Проверка: `cargo nextest run -p ide-db` → проходят; каждое падение повторить на чистом `upstream/main`.
- [x] 4.4 Проверка: `git diff --stat upstream/main` → один файл `crates/ide-db/src/conn.rs`. Типы не менялись, `gen:bindings` и проверка в приложении не нужны.
- [x] 4.5 Проверка: `openspec validate review-data-hex-blob-encoding --strict` → valid. Записать `done` на доску, отдать числа и пути к `/tmp/hex-before.txt` и `/tmp/hex-after.txt`.
