# Сканирование generated-sources обходит весь репозиторий при каждом ServiceReady, обновлении проекта и сборке Maven

Тип — производительность. Нашли при статическом ревью main. Стоимость зависит от размера репозитория, мы её не измеряли.

## Проблема

1. jdtls присылает `language/status` типа `ServiceReady` или `ProjectStatus` (смена POM, синхронизация Maven, другие профили). Обработчик зовёт `java_import_ready` или `java_projects_updated` (`crates/ide-lsp/src/handler.rs:872-882`).
2. Оба метода зовут `sync_generated_sources` (`crates/ide-lsp/src/jdtls.rs:917-940`). Тот в `spawn_blocking` запускает `generated::scan(&root)` (`crates/ide-lsp/src/jdtls/generated.rs:42-55`).
3. `scan` вызывает `collect_modules` (`generated.rs:85-111`). Функция рекурсивно спускается на глубину до 16 по всем каталогам под корнем сервера. Пропускает только скрытые каталоги, `node_modules`, `target` и сборочный каталог модуля. `src`, `build`, `dist`, `venv`, `vendor` и подобные обходит. В каждом каталоге делает `read_dir` и проверку `pom.xml`.
4. Для каждого найденного модуля `build_dir` (`generated.rs:205-230`) читает `pom.xml` и до 8 родительских POM и каждый раз вырезает комментарии.
5. После каждой сборки Maven `sync_maven_generated_sources` (`jdtls.rs:850-864`) снова зовёт `sync_generated_sources`, и тот же обход повторяется. Если запущен ещё сервер, который сам не импортирует Maven (java-analyzer), `notify_generated_sources` (`jdtls.rs:871-915`) делает через `generated::java_files` ещё один обход с `collect_modules`. Для одного jdtls второго обхода нет: список таких серверов пуст и функция выходит сразу.
6. Здесь расходится: список модулей Maven нам и так знает jdtls, а мы каждый раз собираем его с диска. В большом монорепозитории это тысячи `read_dir` и чтений POM на каждое событие. UI не замирает (работа в `spawn_blocking`), но занимает поток пула и диск.

Где именно проблема: список модулей строится обходом диска при каждом событии, без кэша и без использования данных jdtls.

## Что меняем

- Берём список модулей у JDT (`java.project.getAll`, его уже использует `drain` в координаторе сборок) вместо обхода диска.
- Либо кэшируем пару (список модулей, mtime POM) и не спускаемся ниже `src` модуля и известного сборочного каталога.
- Если первый обход не нашёл модулей Maven, второй не запускаем.

## Не меняется

- Набор корней generated-sources, который уходит в jdtls командой `GENERATED_SOURCES`: тот же для тех же проектов.
- Поведение для проектов без Maven.
- Правило, что запущенный jdtls не стартует из-за сборки Maven.

## Критерий проверки

- Юнит-тесты `generated.rs` (раскладка модулей, `build_dir` с родительскими POM) остаются зелёными. Не запускали.
- Замер: считаем вызовы `read_dir` (счётчиком или strace) во время синхронизации Maven в репозитории примерно с 50 тысячами каталогов, до и после. Не измеряли.
- `language_smoke` для Java на Maven-фикстуре, чтобы убедиться, что generated-sources по-прежнему попадают в classpath. Не запускали.

## Открытые вопросы

- Годится ли `java.project.getAll` для модулей, которые jdtls ещё не импортировал, а generated-sources уже лежат на диске: не проверяли.
- Какой размер репозитория делает обход заметным: не знаем, замера нет.
- Когда в репозитории несколько корней серверов, как делить кэш между ними: решим при взятии в работу.

## Решение

- Решение: берём с поправкой: в отчёте ревью про второй обход после сборки сказано шире, чем в коде. Для одного jdtls обход один, второй есть только при запущенном сервере без собственного импорта Maven.
- Приоритет P3, сложность M (наша оценка).
- Общие файлы: `crates/ide-lsp/src/jdtls.rs`, `crates/ide-lsp/src/jdtls/generated.rs`. `jdtls.rs` правят и другие change по ide-lsp (например `review-lsp-minor-fixes`), порядок согласовать при apply.

## Текст для GitHub issue

Title: jdtls: generated-sources scan walks the whole repository on every ServiceReady, project update and Maven build

**Summary**

`generated::scan` discovers Maven modules by recursively walking the server root (depth up to 16) and re-reading POMs, and it runs on every `ServiceReady`, every `ProjectStatus` and after every Maven build. In a large monorepo this is a lot of repeated disk work. Found by code reading; suspected cost, not measured.

**Mechanism**

1. jdtls sends `language/status` `ServiceReady` or `ProjectStatus`; the handler calls `java_import_ready` / `java_projects_updated` (`crates/ide-lsp/src/handler.rs:872-882`).
2. Both call `sync_generated_sources` (`crates/ide-lsp/src/jdtls.rs:917-940`), which runs `generated::scan` in `spawn_blocking` (`crates/ide-lsp/src/jdtls/generated.rs:42-55`).
3. `collect_modules` (`generated.rs:85-111`) walks every directory under the root except hidden ones, `node_modules`, `target` and the module build dir: `read_dir` plus an `is_file()` check for `pom.xml` in each.
4. `build_dir` (`generated.rs:205-230`) reads each module's POM and up to 8 parent POMs and strips comments, every time.
5. After each Maven build `sync_maven_generated_sources` (`jdtls.rs:850-864`) runs `sync_generated_sources` again; when a Java server that does not import Maven itself is running, `notify_generated_sources` (`jdtls.rs:871-915`) adds a second walk through `generated::java_files`.
6. All of this is in `spawn_blocking`, so the UI stays responsive, but it occupies a blocking-pool thread and does repeated filesystem reads.

**Expected vs actual**

- Expected: module discovery cost does not grow with every unrelated directory, and is not repeated when nothing changed.
- Actual: a full directory walk and POM re-read on each event.

**Proposed fix**

- Get the module list from JDT (`java.project.getAll`, already used by the build coordinator) instead of walking the disk.
- Or cache (module list, POM mtimes) and prune below a module's `src` and its build dir.
- Skip the second walk when the first found no Maven modules.

**How to verify**

Not measured. Suggested: count `read_dir` calls during a Maven sync in a repository with about 50k directories, before and after, and run the Java `language_smoke` test on a Maven fixture to confirm generated sources still reach the classpath. Not reproduced or run for this issue.
