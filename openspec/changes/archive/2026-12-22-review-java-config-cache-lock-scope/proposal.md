# Запрос навигации по конфигурации держит замок кэша на время обхода каталогов и разбора файлов

Тип — стабильность. Нашли при статическом ревью main. Область замка видна в коде, как часто это приводит к задержкам, не знаем.

## Проблема

1. Пользователь запрашивает навигацию по ключу конфигурации (Ctrl+клик, Find Usages). `configuration_files` запускается в `spawn_blocking` (`crates/ide-lsp/src/jdtls/configuration.rs:464`).
2. Первой строкой функция берёт `cache.lock()` (`configuration.rs:498`) и держит этот `parking_lot::Mutex` до конца функции.
3. Под замком она обходит дерево модуля через `ignore::WalkBuilder` (до 50 000 записей), читает файлы и разбирает до 2000 файлов по 2 МБ (`configuration.rs:500-590`).
4. Параллельно файловый наблюдатель присылает создание или удаление файла. `dispatch_watched_files` (`crates/ide-lsp/src/lib.rs:4964`) зовёт `self.configuration_cache.lock().invalidate_paths()`. То же делает `did_rename_files` (`lib.rs:4885`).
5. Здесь расходится: пока запрос идёт (в большом модуле это секунды), обработчик наблюдателя стоит на обычном мьютексе. Если он выполняется на потоке async-рантайма, этот поток тоже занят ожиданием. Второй запрос конфигурации встаёт в очередь за первым.
6. Вдобавок `invalidate_paths` сбрасывает кэш обхода (`roots`) при любом создании или удалении файла где угодно в проекте: временные файлы редактора, вывод сборки, не исключённый наблюдателем. Следующий запрос обходит модуль заново.

Где именно проблема: замок кэша держится на всё время дорогой работы, а инвалидация срабатывает на любое создание или удаление файла.

## Что меняем

- Не держим замок на время обхода и разбора: копируем закэшированные пути, отпускаем замок, работаем, потом коротко берём замок и записываем результат. Либо заменяем общий замок счётчиком поколений.
- Сбрасываем `roots` только если создан или удалён файл с расширением конфигурации (`language(path).is_some()`) или каталог.

## Не меняется

- Состав найденных мест и порядок результатов.
- Лимиты (50 000 записей, 2000 файлов, 2 МБ на файл).
- Учёт несохранённых правок (overlay).

## Критерий проверки

- Юнит-тест в `configuration.rs`: загрузчик с `sleep` держит запрос, параллельно меряем, сколько ждёт `invalidate_paths`. До исправления ждёт, после нет. Не писали.
- Существующий тест `file_cache_tracks_edits_overlays_removals_and_limits` остаётся зелёным. Не запускали.
- Замер на большом модуле: не измеряли.

## Открытые вопросы

- На каком потоке ждут замок. `dispatch_watched_files` зовёт обработчик наблюдателя за файлами, `FsChanged` в интерфейс уходит раньше него (`crates/ide-vfs/src/watch.rs:105`). `did_rename_files` вызывается прямо в async-команде перемещения файла (`crates/ide-host/src/ops/refactor.rs:281`), там ожидание держит поток рантайма.
- Если замок не держать, два параллельных запроса могут обойти модуль дважды: приемлемо ли это или нужна общая задача на корень. Решим при взятии в работу.

## Решение

- Решение: берём с поправкой: серьёзность зависит от ответа на первый вопрос выше, до его проверки считаем стабильностью средней тяжести, а не блокировкой UI.
- Приоритет P2, сложность S (наша оценка).
- Общие файлы: `crates/ide-lsp/src/jdtls/configuration.rs`, места вызова `invalidate_paths` в `crates/ide-lsp/src/lib.rs`. `lib.rs` правят и другие change по ide-lsp, порядок согласовать при apply.

## Сверка 2026-12-22

Сверяли с upstream/main 87f5a2882 чтением кода, ничего не запускали.

- Область замка прежняя, польза низкая. По умолчанию Java обслуживает java-analyzer, jdtls — запасной (`fallback = true` в `languages/java.toml`), поэтому касается только тех, кто работает на jdtls. Долгим бывает только первый обход модуля: дальше список путей и ключи берутся из кэша, а разбирают только YAML, properties и XML. Сложность S, риск низкий.
- Предлагаем не делать, пока нет замера, где ожидание заметно.

## Текст для GitHub issue

Title: LSP: configuration-navigation query holds the cache mutex during a directory walk and file parsing

**Summary**

`configuration_files` takes the `ConfigurationCache` mutex at its start and holds it while it walks the module tree and parses configuration files. The file-watcher dispatch and rename handling need the same mutex to invalidate the cache, so they wait for the whole query. Lock scope confirmed by code reading; how often it causes a visible stall is not known.

**Mechanism**

1. A configuration lookup runs `configuration_files` in `spawn_blocking` (`crates/ide-lsp/src/jdtls/configuration.rs:464`).
2. It does `let mut cache = cache.lock();` (`configuration.rs:498`) and keeps the guard to the end of the function.
3. Under the lock it walks the module with `ignore::WalkBuilder` (up to 50,000 entries), reads files and parses up to 2000 files of up to 2 MB.
4. `dispatch_watched_files` (`crates/ide-lsp/src/lib.rs:4964`) and `did_rename_files` (`lib.rs:4885`) call `configuration_cache.lock().invalidate_paths()` on any created or removed file.
5. While a query runs (seconds in a big module) those calls block on a plain `parking_lot::Mutex`; if they run on an async worker, that worker is blocked too. A second configuration query is serialized behind the first.
6. `invalidate_paths` clears the cached walk on any created or removed file in the project (editor temp files, build output the watcher does not exclude), so the next query walks the module again.

**Expected vs actual**

- Expected: invalidation never waits for a running query; unrelated file events do not drop the walk cache.
- Actual: invalidation waits for the whole query; every create/remove drops the cache.

**Proposed fix**

- Copy the cached paths out, release the lock, do the walk and parsing, then re-acquire briefly to store results (or use a generation counter instead of one global lock).
- Invalidate `roots` only when the path has a configuration extension (`language(path).is_some()`) or is a directory.

**How to verify**

Not measured. Suggested: a unit test where a loader sleeps while holding the query, measuring how long `invalidate_paths` waits, before and after. Whether the watcher dispatch runs on an async worker was not checked. Nothing was run for this issue.

## Итог

2026-12-22. Не стоит делать, замера нет. Замок в upstream/main держится так же (`configuration_files`, `crates/ide-lsp/src/jdtls/configuration.rs:498`), но долгим бывает только первый обход модуля, и касается это только jdtls, а он запасной сервер. Вернуться стоит, если замер покажет заметное ожидание.
