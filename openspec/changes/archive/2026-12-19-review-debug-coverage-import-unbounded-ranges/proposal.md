# Ограничить диапазоны строк и число веток при чтении отчётов покрытия

Тип — исправление (стабильность). Находка статического ревью; код читали, не запускали.

## Проблема

Читатели отчётов покрытия разворачивают числа из файла в циклы и ничем их не ограничивают. Битый или подсунутый отчёт (например, артефакт CI из чужого PR) заставляет IDE выделять память, пока процесс не умрёт.

1. Пользователь запускает импорт отчёта покрытия, или завершается запуск с покрытием. `ide-host` вызывает `ide_coverage::import` (`crates/ide-host/src/ops/coverage.rs:57`, сам импорт — `crates/ide-coverage/src/import.rs:40-48`) или `ide_coverage::collect` (`crates/ide-coverage/src/lib.rs:199-238`) на блокирующем потоке.
2. Go-профиль. Для блока `x.go:1.1,4000000000.1 1 1` функция `goprofile::parse` проверяет только `first == 0 || last < first` (`crates/ide-coverage/src/goprofile.rs:46`) и идёт циклом `for n in first..=last` (`goprofile.rs:50-53`). На каждой итерации `acc.line(...)` вставляет запись в `BTreeMap`, а `acc.branch(..., range.to_owned(), ...)` ещё и выделяет `String`. Здесь расходится: размер цикла берётся из файла как есть, четыре миллиарда итераций съедают память задолго до конца.
3. JaCoCo. Строка `<line nr="1" mb="4000000000" cb="0"/>` даёт цикл `for i in 0..mb + cb` (`crates/ide-coverage/src/jacoco.rs:131`), на каждой итерации — `String`-ключ ветки. `mb` и `cb` — `u32` (`jacoco.rs:84-86`), поэтому при `mb = u32::MAX, cb = 1` сложение переполняется: в debug-сборке паника, в release (в `[profile.release]` корневого `Cargo.toml` `overflow-checks` не включён) тихо получается 0.
4. Cobertura. `condition-coverage="0% (0/4000000000)"` разбирается в `(covered, total)` (`crates/ide-coverage/src/cobertura.rs:31-35`) и даёт цикл `for i in 0..total` (`cobertura.rs:86`) с тем же эффектом. Что `covered <= total`, тоже никто не проверяет.
5. Rust при нехватке памяти не возвращает ошибку, а прерывает процесс. Падает вся IDE, а не только импорт.

Где именно проблема: парсеры считают `last - first`, `mb + cb` и `total` из отчёта надёжными размерами.

## Что меняем

- В Go-профиле отбрасываем блок, у которого `last - first` больше разумного предела (порядок 100 000 строк), как уже отбрасываем другие кривые строки.
- В JaCoCo складываем через `mb.checked_add(cb)` и ограничиваем число веток на строку (порядок 1024).
- В Cobertura ограничиваем `total` тем же пределом и требуем `covered <= total`.
- Можно добавить общий предел на число записей `(файл, строка)` за импорт и при превышении возвращать понятную `IdeError::invalid`. Решим при взятии в работу.

## Не меняется

Нормальные отчёты читаются так же, результат `CoverageSuite` для них не меняется. Форматы и команды импорта не трогаем. Существующие тесты крейта `ide-coverage` проходят без правок.

## Критерий проверки

Юнит-тесты в `goprofile.rs`, `jacoco.rs`, `cobertura.rs`: на вход — три строки из шагов 2–4, ожидаем, что разбор быстро завершается, а кривая строка пропущена. Для JaCoCo — отдельный тест на `mb = u32::MAX, cb = 1` без паники в debug. Время и память не измеряли.

## Открытые вопросы

- Какие пределы взять: 100 000 строк на блок и 1024 ветки на строку — навскидку, без проверки на реальных отчётах больших проектов.
- Сверять ли `last` с числом строк файла, если файл есть на диске? Это лишнее чтение файлов, решим при дизайне.
- Падение процесса мы не воспроизводили; вывод сделан по коду.

## Текст для GitHub issue

Title: Coverage report import trusts line ranges and branch counts from the file (hang / OOM)

**Summary**

The coverage readers (Go cover profile, JaCoCo, Cobertura) turn numbers taken straight from the report into loop bounds without any upper limit. A corrupted or hostile report (for example a CI artifact from an untrusted PR) makes the IDE allocate until the process is killed. Found by code reading; not reproduced.

**Mechanism**

1. The user imports a coverage report, or a coverage run finishes. `ide_coverage::import` (`crates/ide-coverage/src/import.rs:40-48`, called from `crates/ide-host/src/ops/coverage.rs:57`) or `ide_coverage::collect` (`crates/ide-coverage/src/lib.rs:199-238`) runs on a blocking thread.
2. Go profile: for a block `x.go:1.1,4000000000.1 1 1`, `goprofile::parse` only checks `first == 0 || last < first` (`crates/ide-coverage/src/goprofile.rs:46`) and then loops `for n in first..=last` (`goprofile.rs:50-53`). Each iteration inserts a `BTreeMap` entry and allocates a `String` branch key (`range.to_owned()`).
3. JaCoCo: `<line nr="1" mb="4000000000" cb="0"/>` drives `for i in 0..mb + cb` (`crates/ide-coverage/src/jacoco.rs:131`), one `String` key per iteration. `mb`/`cb` are `u32` (`jacoco.rs:84-86`); with `mb = u32::MAX, cb = 1` the addition overflows: panic in debug builds, silent wrap to 0 in release.
4. Cobertura: `condition-coverage="0% (0/4000000000)"` (parsed at `crates/ide-coverage/src/cobertura.rs:31-35`) drives `for i in 0..total` (`cobertura.rs:86`) the same way; `covered <= total` is not checked either.
5. Allocation failure aborts the whole IDE process, not just the import.

**Expected vs actual**

- Expected: a malformed line is skipped (as other malformed lines already are), or the import fails with a clear error.
- Actual: the parser loops billions of times, memory grows until the process is killed.

**Proposed fix**

- Go: skip a block whose span `last - first` exceeds a sane limit (e.g. 100 000 lines).
- JaCoCo: `mb.checked_add(cb)` and cap the per-line branch count (e.g. 1024).
- Cobertura: cap `total` the same way and require `covered <= total`.
- Optionally cap the total number of `(file, line)` entries per import and return `IdeError::invalid`.

**How to verify**

Unit tests in `goprofile.rs`, `jacoco.rs` and `cobertura.rs` that feed the three malformed lines above and assert the parse returns quickly with the line skipped; a JaCoCo test with `mb = u32::MAX, cb = 1` that must not panic in debug. The limits above are a guess and have not been checked against large real-world reports. Nothing has been measured yet.

## Решение

- Решение: берём с поправкой
- Приоритет: P0, сложность M
- Что поправить в proposal перед apply: общий бюджет сделать обязательным, учитывать строки, ветки и объём работы по всем отчётам одного collect; ограничений на отдельный блок недостаточно. Проверять включительную длину диапазона, checked_add, covered <= total, до изменения аккумулятора. При исчерпании бюджета возвращать IdeError::invalid. Тесты с корректной обёрткой формата (mode:, `<sourcefile>`, `<class>` с branch="true"). Новые пользовательские сообщения занести в en.json и zh.json.
- Порядок и зависимости: брать первым в группе, независим от консоли, Attach и профайлера. Блокирует оптимизацию аккумулятора (пункт 3 в review-debug-minor-fixes) и пункт 2 по общим файлам ide-coverage. Файлы: ide-coverage/src/{goprofile,jacoco,cobertura,lib,import}.rs, при необходимости lcov.rs, simplecov.rs.
- Не проверено: падение не воспроизводилось; пороговые значения не проверены, риск отсечения корректных крупных отчётов.
