# Мелкие исправления в поддержке Java и языковых серверов по итогам ревью

Тип — пакет мелких исправлений (производительность и стабильность). Нашли при статическом ревью main. Ничего не собирали, не запускали и не измеряли. Каждый пункт — отдельная issue и отдельный PR.

## Проблема

- Пункт 1. Ошибки запуска фильтруются по области раньше, чем по важности.
  1.  Запуск Java не собрался. `launch_compile_errors` (`crates/ide-lsp/src/jdtls.rs:536`) прогоняет через `scope.includes(path)` каждую пару (путь, диагностика) из снимка сервера.
  2.  `includes` (`jdtls.rs:508`) зовёт `launch_path` (`jdtls.rs:422`), а тот делает `dunce::canonicalize` и идёт вверх по предкам, пока один не найдётся. Это минимум один вызов файловой системы на диагностику. Если область не задана (`roots` пустой), `includes` возвращает true сразу и этого не делает.
  3.  Фильтр по `DiagnosticSeverity::ERROR` стоит позже, в `compile_errors` (`jdtls.rs:402`).
  4.  Здесь расходится: при 30 000 предупреждений упавшая сборка делает 30 000 и более канонизаций на блокирующем потоке, чтобы показать 10 ошибок.

  Где именно проблема: дорогой фильтр по пути стоит до дешёвого фильтра по важности.

- Пункт 2. Профили форматтера Eclipse лежат в общих файлах каталога данных.
  1.  `configure_formatter` для стиля `intellij` и для умолчания с отступами пишет профиль в `<data_dir>/lsp/jdtls/intellij.xml` или `indent.xml` и указывает jdtls на этот путь (`crates/ide-lsp/src/jdtls/formatter.rs:107-114`, `:140-146`).
  2.  Имя файла от проекта не зависит, а содержимое зависит от настроек отступа проекта (размер табуляции, пробелы).
  3.  `configure_formatter` вызывается при каждой подготовке конфигурации сервера (`crates/ide-host/src/project.rs:469`), поэтому обновление настроек в окне A сначала перезапишет файл своим содержимым. Окно гонки — пока jdtls стартует: A записал профиль, B записал свой, jdtls проекта A прочитал чужой. Так бывает, когда при запуске восстанавливаются сразу два окна.
  4.  Здесь расходится: форматирование в окне A идёт с отступами окна B до следующего обновления конфигурации.

  Где именно проблема: общий путь файла при проектном содержимом. Не воспроизводили.

- Пункт 3. GDScript: IDE подключается к любому слушателю на настроенном порту.
  1.  При `connect = "127.0.0.1:6005"` (`languages/gdscript.toml:15,25`) первым шагом идёт `probe(&addr)` (`crates/ide-lsp/src/tcp.rs:79-84`). Если там кто-то принимает соединения, IDE использует его, не проверяя, чей это проект.
  2.  Редактор Godot с другим проектом тоже слушает 6005, и навигация по GDScript этого проекта отвечает от чужого редактора.
  3.  `free_port` (`tcp.rs:57-59`) занимает порт, читает номер и отпускает. Между этим и биндом дочернего процесса порт может занять другой процесс, и `probe(&target)` (`tcp.rs:139-142`) подключится к нему.
  4.  Дочерний процесс не проверяется на то, что порт открыл именно он: `try_wait` вызывается только после неудачной пробы.
  5.  Здесь расходится: подключение по номеру порта без проверки, к чему подключились. Само подключение к открытому редактору задумано (комментарий в `gdscript.toml`), нет проверки проекта. Не воспроизводили.

  Где именно проблема: ответивший на порт не сверяется с проектом и с запущенным нами процессом.

- Пункт 7. Упавшая команда проекта повторяется до четырёх минут, если в сообщении есть «cannot find» или «no project».
  1.  `jdtls_project_command` (`crates/ide-lsp/src/jdtls.rs:1294`) повторяет команду, пока `not_imported(&e)` истинно и не прошло `IMPORT_WAIT` = 240 с. Между попытками спит 1,5 с и зовёт `unconfigured_module`.
  2.  `not_imported` (`jdtls.rs:628`) сравнивает подстроки в нижнем регистре: `cannot find`, `no project` и другие.
  3.  Здесь расходится: любая другая ошибка jdtls с такими словами (не найден JDK или класс внутри команды) считается «ещё импортируется». Run и Debug висят до четырёх минут, а потом показывают настоящую ошибку.

  Где именно проблема: слишком широкие подстроки в признаке «проект ещё не импортирован». Не воспроизводили.

## Что меняем

- Пункт 1. В `launch_compile_errors` сначала фильтруем по `DiagnosticSeverity::ERROR`, потом по области. Либо кэшируем каноническую форму по родительскому каталогу.
- Пункт 2. Добавляем в имя файла хеш содержимого профиля (`indent-<хеш>.xml`, `intellij-<хеш>.xml`): одинаковые настройки делят файл, разные не мешают друг другу.
- Пункт 3. Для первой пробы требуем явную настройку или шлём `initialize` с `rootUri` и сверяем папку проекта перед повторным использованием. Порт передаём дочернему процессу после резервирования (держим слушателя до самого запуска) и проверяем `try_wait` перед принятием соединения.
- Пункт 7. Сопоставляем точные сообщения jdtls о нехватке проекта (целые фразы) либо сначала проверяем `server.java_ready` и повторяем, пока идёт импорт.

## Не меняется

- Состав и порядок показываемых ошибок запуска (пункт 1).
- Содержимое профилей форматтера и выбор стиля (пункт 2).
- Режим «подключиться к открытому редактору Godot» для того же проекта (пункт 3).
- Ожидание импорта, когда проект действительно ещё не импортирован (пункт 7).

## Критерий проверки

- Пункт 1. Юнит-тест `launch_compile_errors` на 30 000 предупреждений: время до и после. Не писали и не измеряли.
- Пункт 2. Открываем два проекта с отступами 2 и 8, форматируем файл в первом. Не проверяли.
- Пункт 3. Запускаем Godot с проектом X и открываем проект Y в IDE. Не проверяли.
- Пункт 7. Юнит-тест `not_imported("Cannot find the main class")` (ожидаем false). Не запускали.

Для всех пунктов — `cargo test -p ide-lsp` целиком. Не запускали.

## Открытые вопросы

- Пункт 3: как надёжно узнать у Godot, какому проекту принадлежит слушатель. Сам Godot это не сообщает, не проверяли. Возможно, стоит оставить как есть и только проверять `try_wait`.
- Пункт 7: полный список фраз jdtls о ненайденном проекте не собирали, проверять нужно по исходникам jdtls.
- Пункт 2: как именно jdtls перечитывает файл профиля, не проверяли.

## Снято при сверке 2026-12-22

Сверяли с upstream/main 87f5a2882 чтением кода, ничего не запускали. Номера оставшихся пунктов прежние.

- Пункт 4 (поиск `.kt` в сессии Maven): не стоит делать. `IsolatedOutput` подключает только сборка моста Kotlin (`crates/ide-build/src/kotlin_bridge.rs`), а не каждая сборка Maven. Обход каталогов мал рядом с самой сборкой.
- Пункт 5 (`KotlinLibraries.reconcile`): не стоит делать. Слушатель включается только после `openidea.kotlin.replace`, события склеиваются на 200 мс, бесконечный цикл остался догадкой.
- Пункт 6 (Find Implementations): предложенная замена небезопасна. `inherited` ищет реализацию в суперклассах, которые сами не реализуют интерфейс, а иерархия из `CreateTypeHierarchyOperation` построена от интерфейса вниз и всю цепочку таких суперклассов может не содержать (вывод по коду, не запускали). Без замера не трогаем.

## Решение

- Пункты независимы, по одному PR, польза у всех низкая. Пункты 1, 2 и 7 касаются только jdtls, а по умолчанию Java обслуживает java-analyzer. 1 — P3, S; 2 — P3, S; 3 — P3, M, после ответа на вопрос о Godot; 7 — P3, S, но только после сбора реальных сообщений jdtls: сейчас непонятно, какая ошибка с «cannot find» приходит и не нужна ли она для ожидания импорта.
- Файлы: `crates/ide-lsp/src/jdtls.rs` (1, 7), `crates/ide-lsp/src/jdtls/formatter.rs` (2), `crates/ide-lsp/src/tcp.rs` и `languages/gdscript.toml` (3).

## Текст для GitHub issue

### Issue 1

Title: Java launch: compile-error scoping canonicalizes every diagnostic path, warnings included, before filtering by severity

**Summary**

When a Java launch fails, `launch_compile_errors` resolves the real path of every diagnostic in the server snapshot (warnings too) before the severity filter removes them. Order of filters confirmed by code reading; impact not measured.

**Mechanism**

1. `launch_compile_errors` (`crates/ide-lsp/src/jdtls.rs:536`) calls `scope.includes(path)` for every `(path, diagnostic)`.
2. `includes` (`jdtls.rs:508`) calls `launch_path` (`jdtls.rs:422`): `dunce::canonicalize` on the path and its ancestors until one resolves, at least one filesystem call per diagnostic. When the scope has no roots, `includes` returns early.
3. The `ERROR` severity filter runs later in `compile_errors` (`jdtls.rs:402`).
4. With 30,000 warnings, a failed build does 30,000+ canonicalizations on a blocking thread to show at most 10 errors.

**Expected vs actual**

- Expected: only errors are scoped.
- Actual: every diagnostic is scoped first.

**Proposed fix**

Filter by `DiagnosticSeverity::ERROR` first, then by scope; or cache the canonical form per parent directory.

**How to verify**

Not measured. Suggested: unit test with 30,000 warning diagnostics timing `launch_compile_errors` before and after. Not run.

### Issue 2

Title: Java formatter: generated Eclipse profiles are shared files in the data directory

**Summary**

`configure_formatter` writes `intellij.xml` / `indent.xml` into a fixed path under the data directory, but their content depends on the project's indent settings. Two projects or windows with different settings overwrite each other's profile. Suspected from code reading; not reproduced.

**Mechanism**

1. For the `intellij` style and for the default style with indent overrides, `configure_formatter` writes a profile to `<data_dir>/lsp/jdtls/intellij.xml` or `indent.xml` and points jdtls at it (`crates/ide-lsp/src/jdtls/formatter.rs:107-114`, `:140-146`).
2. The file name is independent of the project; the content depends on tab size and insert-spaces settings.
3. Two projects with different settings replace each other's file; jdtls re-reads it on its next configuration update.
4. Formatting in project A can then use project B's tab size.

**Expected vs actual**

- Expected: each project formats with its own indent settings.
- Actual: the last writer wins for all.

**Proposed fix**

Include a project or server id in the file name (`indent-<hash>.xml`), or pass the profile content through the settings URL once per root.

**How to verify**

Not tested. Suggested: open two projects with tab size 2 and 8 and format a file in the first.

### Issue 3

Title: GDScript: the IDE attaches to any listener on the configured Godot port, and the free port can be taken before use

**Summary**

With `connect = "127.0.0.1:6005"` the IDE first probes the port and uses whatever answers, without checking which project it serves. The dynamically chosen free port can also be taken by another process before the child binds it. Suspected from code reading; not reproduced.

**Mechanism**

1. `connect_or_start` calls `probe(&addr)` first (`crates/ide-lsp/src/tcp.rs:79-84`); anything that accepts is used (`languages/gdscript.toml:15,25`).
2. A Godot editor open for another project also listens on 6005, so navigation in this project is answered by the other project's editor.
3. `free_port` (`tcp.rs:57-59`) binds, reads the port and drops the listener. Before the child binds it, another process can take it, and `probe(&target)` (`tcp.rs:139-142`) connects to that process.
4. `try_wait` on the child is only done after a failed probe, so it is not verified that the child opened the port.

**Expected vs actual**

- Expected: connect only to a server for this project and to our own child.
- Actual: connect to whoever answers on the port.

**Proposed fix**

For the first probe, require an explicit setting, or send `initialize` with `rootUri` and compare the workspace folder before reuse. Reserve the port until just before spawn and check `try_wait` before accepting the connection.

**How to verify**

Not tested. Suggested: start the Godot editor with project X, open project Y in the IDE and check which project answers.

### Issue 7

Title: A failing jdtls project command is retried for up to four minutes if its message contains "cannot find" or "no project"

**Summary**

`jdtls_project_command` treats any error whose lowercased message contains `cannot find` or `no project` as "project still importing" and retries for up to 240 s, delaying the real error for Run and Debug. Suspected from code reading; not reproduced.

**Mechanism**

1. `jdtls_project_command` (`crates/ide-lsp/src/jdtls.rs:1294`) retries while `not_imported(&e)` holds and `IMPORT_WAIT` (240 s) has not passed, sleeping 1.5 s and calling `unconfigured_module` each time.
2. `not_imported` (`jdtls.rs:628`) matches substrings, including `cannot find` and `no project`.
3. A different jdtls failure with such wording (for example a JDK or class not found inside the command) is treated as "still importing", so Run and Debug hang for up to four minutes before the real error is shown.

**Expected vs actual**

- Expected: retry only while the project import is really running.
- Actual: retry on any message with these substrings.

**Proposed fix**

Match the exact jdtls messages for a missing project (full sentences), or check `server.java_ready` first and retry only while the import runs.

**How to verify**

Not run. Suggested: unit test of `not_imported` with `"Cannot find the main class"` (expected false).

## Итог

Дата: 2026-12-24. Код читали на upstream/main 0fa5739f7, ничего не собирали и не запускали.

Вердикт: не делаем.

Причина: пункты 1, 2 и 7 касаются только запасного сервера jdtls, для пункта 3 нет способа узнать проект у Godot. Файлы пользователя ни один пункт не теряет.

Что осталось реальным, но не стоит PR:

- Пункт 1: лишние обращения к диску при многих предупреждениях.
- Пункт 2: два окна с разными отступами делят профиль форматтера. Файл может получить чужие отступы, это видно и отменяется.
- Пункт 3: IDE может подключиться к Godot с другим проектом.
- Пункт 7: ошибка с «cannot find» показывается с задержкой до четырёх минут.
