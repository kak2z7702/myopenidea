# Мелкие исправления в поддержке Java и языковых серверов по итогам ревью

Тип — пакет мелких исправлений (производительность и стабильность). Нашли при статическом ревью main. Ничего не собирали, не запускали и не измеряли. Каждый пункт — отдельная issue и отдельный PR.

## Проблема

1. Ошибки запуска фильтруются по области раньше, чем по важности.
   1. Запуск Java не собрался. `launch_compile_errors` (`crates/ide-lsp/src/jdtls.rs:534-545`) прогоняет через `scope.includes(path)` каждую пару (путь, диагностика) из снимка сервера.
   2. `includes` (`jdtls.rs:506-518`) зовёт `launch_path` (`jdtls.rs:420-430`), а тот делает `dunce::canonicalize` и идёт вверх по предкам, пока один не найдётся. Это минимум один вызов файловой системы на диагностику. Если область не задана (`roots` пустой), `includes` возвращает true сразу и этого не делает.
   3. Фильтр по `DiagnosticSeverity::ERROR` стоит позже, в `compile_errors` (`jdtls.rs:400-418`).
   4. Здесь расходится: при 30 000 предупреждений упавшая сборка делает 30 000 и более канонизаций на блокирующем потоке, чтобы показать 10 ошибок.

   Где именно проблема: дорогой фильтр по пути стоит до дешёвого фильтра по важности.

2. Профили форматтера Eclipse лежат в общих файлах каталога данных.
   1. `configure_formatter` для стиля `intellij` и для умолчания с отступами пишет профиль в `<data_dir>/lsp/jdtls/intellij.xml` или `indent.xml` и указывает jdtls на этот путь (`crates/ide-lsp/src/jdtls/formatter.rs:107-114`, `:140-146`).
   2. Имя файла от проекта не зависит, а содержимое зависит от настроек отступа проекта (размер табуляции, пробелы).
   3. Два окна или проекта с разными настройками отступа пишут в один файл, каждая запись заменяет предыдущую. jdtls перечитывает файл при следующем обновлении конфигурации.
   4. Здесь расходится: форматирование в окне A идёт с табуляцией окна B, после того как B открыли или перенастроили.

   Где именно проблема: общий путь файла при проектном содержимом. Не воспроизводили.

3. GDScript: IDE подключается к любому слушателю на настроенном порту.
   1. При `connect = "127.0.0.1:6005"` (`languages/gdscript.toml:15,25`) первым шагом идёт `probe(&addr)` (`crates/ide-lsp/src/tcp.rs:79-84`). Если там кто-то принимает соединения, IDE использует его, не проверяя, чей это проект.
   2. Редактор Godot с другим проектом тоже слушает 6005, и навигация по GDScript этого проекта отвечает от чужого редактора.
   3. `free_port` (`tcp.rs:57-59`) занимает порт, читает номер и отпускает. Между этим и биндом дочернего процесса порт может занять другой процесс, и `probe(&target)` (`tcp.rs:139-142`) подключится к нему.
   4. Дочерний процесс не проверяется на то, что порт открыл именно он: `try_wait` вызывается только после неудачной пробы.
   5. Здесь расходится: подключение по номеру порта без проверки, к чему подключились. Само подключение к открытому редактору задумано (комментарий в `gdscript.toml`), нет проверки проекта. Не воспроизводили.

   Где именно проблема: ответивший на порт не сверяется с проектом и с запущенным нами процессом.

4. Мост Kotlin: каждая сессия Maven обходит все каталоги каждого модуля в поисках `.kt`.
   1. `afterProjectsRead` зовёт `hasKotlin(basedir, basedir, projects)` для каждого модуля (`java/kotlin-bridge/maven/ai/openidea/kotlin/IsolatedOutput.java:58`, функция на `:88-102`).
   2. Рекурсия останавливается на первом `.kt`. В чисто Java-модуле его нет, и она обходит весь каталог модуля, пропуская по имени только `target`, `build`, `out`, `bin`, `.git`, `node_modules`, `.openidea` и вложенные модули.
   3. Это происходит при каждой сборке Maven из редактора в JVM Maven. Большие каталоги внутри модуля (`dist`, `venv`, `docs`, `.idea`, `data`) обходятся каждый раз.

   Где именно проблема: поиск `.kt` идёт по всему модулю, а не по его корням исходников. Не измеряли.

5. Слушатель библиотек Kotlin пересчитывает реальные пути всех проектов на каждый POST_CHANGE.
   1. Слушатель планирует `reconcileJob` через 200 мс после любого изменения Java-элемента во всём рабочем пространстве (`java/kotlin-bridge/src/ai/openidea/kotlin/KotlinLibraries.java:50`).
   2. `reconcile` (`:70-96`) обходит все Java-проекты и для каждого проекта и каждого нужного элемента зовёт `canonical(location)` и `canonical(URI.create(item.projectUri))`, то есть `getCanonicalFile()`. Для P проектов и K элементов это 2·P·K вызовов файловой системы на событие.
   3. Даже если ничего не изменилось, сравнивается сырой classpath каждого проекта. При импорте или серии сохранений это повторяется.
   4. Сравнение опирается на `Arrays.equals(original, updated)` по `IClasspathEntry`. Если JDT когда-либо нормализует пересобранную запись так, что она не равна сохранённой, `setRawClasspath` будет вызываться на каждое событие и снова порождать POST_CHANGE (бесконечный цикл по 200 мс). Такого случая не нашли, но в коде ничто такой цикл не останавливает.

   Где именно проблема: канонизация по каждому проекту на каждое событие и нет защиты от самоподдерживающегося цикла. Не измеряли.

6. Find Implementations строит иерархию супертипов для каждого подтипа без своей реализации.
   1. Для запроса по методу цикл идёт по `hierarchy.getAllSubtypes(type)` (`java/java-usages/src/ai/openidea/implementations/ImplementationsCommand.java:79-100`).
   2. У подтипа, который метод не переопределяет и не интерфейс, зовётся `inherited` (`:109-120`), а тот делает `type.newSupertypeHierarchy(monitor)`.
   3. Для широко реализованного интерфейса (`Runnable`, `Comparable`, сервисный интерфейс) это одна иерархия на каждый класс без собственной реализации (абстрактные и базовые классы в цепочке).
   4. `ImplementationTargetsCommand.find` делает то же для каждого целевого адреса, но список целей мал.

   Где именно проблема: для поиска унаследованной реализации строится новая иерархия, хотя полная уже есть. Не измеряли.

7. Упавшая команда проекта повторяется до четырёх минут, если в сообщении есть «cannot find» или «no project».
   1. `jdtls_project_command` (`crates/ide-lsp/src/jdtls.rs:1237-1258`) повторяет команду, пока `not_imported(&e)` истинно и не прошло `IMPORT_WAIT` = 240 с. Между попытками спит 1,5 с и зовёт `unconfigured_module`.
   2. `not_imported` (`jdtls.rs:612-621`) сравнивает подстроки в нижнем регистре: `cannot find`, `no project` и другие.
   3. Здесь расходится: любая другая ошибка jdtls с такими словами (не найден JDK или класс внутри команды) считается «ещё импортируется». Run и Debug висят до четырёх минут, а потом показывают настоящую ошибку.

   Где именно проблема: слишком широкие подстроки в признаке «проект ещё не импортирован». Не воспроизводили.

## Что меняем

1. В `launch_compile_errors` сначала фильтруем по `DiagnosticSeverity::ERROR`, потом по области. Либо кэшируем каноническую форму по родительскому каталогу.
2. Добавляем в имя файла профиля идентификатор проекта или сервера (`indent-<хеш>.xml`), либо отдаём содержимое профиля через URL один раз на корень.
3. Для первой пробы требуем явную настройку или шлём `initialize` с `rootUri` и сверяем папку проекта перед повторным использованием. Порт передаём дочернему процессу после резервирования (держим слушателя до самого запуска) и проверяем `try_wait` перед принятием соединения.
4. Ищем `.kt` только в корнях исходников модуля (`project.getCompileSourceRoots()`, `src/main/kotlin`, `src/test/kotlin`).
5. Канонизируем нужные адреса один раз при замене снимка (храним `Map<File, ProjectLibraries>`) и пропускаем события, в дельте которых нет изменений classpath или проекта.
6. Берём уже построенный `hierarchy` (`hierarchy.getSuperclass`) вместо новой иерархии супертипов, `MethodOverrideTester` держим по иерархии.
7. Сопоставляем точные сообщения jdtls о нехватке проекта (целые фразы) либо сначала проверяем `server.java_ready` и повторяем, пока идёт импорт.

## Не меняется

- Состав и порядок показываемых ошибок запуска (пункт 1).
- Содержимое профилей форматтера и выбор стиля (пункт 2).
- Режим «подключиться к открытому редактору Godot» для того же проекта (пункт 3).
- Результат сборки Maven и состав библиотек Kotlin (пункты 4 и 5).
- Результаты Find Implementations (пункт 6).
- Ожидание импорта, когда проект действительно ещё не импортирован (пункт 7).

## Критерий проверки

1. Юнит-тест `launch_compile_errors` на 30 000 предупреждений: время до и после. Не писали и не измеряли.
2. Открываем два проекта с отступами 2 и 8, форматируем файл в первом. Не проверяли.
3. Запускаем Godot с проектом X и открываем проект Y в IDE. Не проверяли.
4. Сборка Maven репозитория из 200 модулей с большой папкой `docs`. Не измеряли.
5. Считаем число и время `reconcile` при переимпорте Maven на 300 модулей. Не измеряли.
6. Find Implementations метода интерфейса с 500 реализациями. Не измеряли.
7. Юнит-тест `not_imported("Cannot find the main class")` (ожидаем false). Не запускали.

Для изменений в Java-коде (пункты 4, 5, 6) дополнительно `pnpm eval` по Java и `language_smoke` для Java, как требует CLAUDE.md проекта. Не запускали. Для пунктов 1, 2, 3, 7 — `cargo test -p ide-lsp` целиком. Не запускали.

## Открытые вопросы

- Пункт 3: как надёжно узнать у Godot, какому проекту принадлежит слушатель. Сам Godot это не сообщает, не проверяли. Возможно, стоит оставить как есть и только проверять `try_wait`.
- Пункт 5: реальный случай, когда JDT нормализует запись и цикл возможен, не нашли. Нужна ли защита (счётчик подряд идущих изменений), решаем при взятии в работу.
- Пункт 7: полный список фраз jdtls о ненайденном проекте не собирали, проверять нужно по исходникам jdtls.
- Пункт 2: как именно jdtls перечитывает файл профиля, не проверяли.

## Решение

- Решение: берём; пункты независимы, делаем по одному PR. Пункты 3 и 5 с поправкой после ответов на вопросы выше.
- Приоритеты и сложность (наши оценки, не измерения): 1 — P3, S; 2 — P3, S; 3 — P3, M; 4 — P3, S; 5 — P3, S; 6 — P3, S; 7 — P2, S.
- Общие файлы: `crates/ide-lsp/src/jdtls.rs` (пункты 1, 7), `crates/ide-lsp/src/jdtls/formatter.rs` (2), `crates/ide-lsp/src/tcp.rs` и `languages/gdscript.toml` (3), `java/kotlin-bridge/` (4, 5), `java/java-usages/` (6). `jdtls.rs` правят также `review-java-generated-sources-scan` и `review-java-refresh-diagnostics-loop`; делать подряд, не параллельно.

## Текст для GitHub issue

### Issue 1

Title: Java launch: compile-error scoping canonicalizes every diagnostic path, warnings included, before filtering by severity

**Summary**

When a Java launch fails, `launch_compile_errors` resolves the real path of every diagnostic in the server snapshot (warnings too) before the severity filter removes them. Order of filters confirmed by code reading; impact not measured.

**Mechanism**

1. `launch_compile_errors` (`crates/ide-lsp/src/jdtls.rs:534-545`) calls `scope.includes(path)` for every `(path, diagnostic)`.
2. `includes` (`jdtls.rs:506-518`) calls `launch_path` (`jdtls.rs:420-430`): `dunce::canonicalize` on the path and its ancestors until one resolves, at least one filesystem call per diagnostic. When the scope has no roots, `includes` returns early.
3. The `ERROR` severity filter runs later in `compile_errors` (`jdtls.rs:400-418`).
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

### Issue 4

Title: Kotlin bridge: each Maven session scans every directory of every module for `.kt` files

**Summary**

`hasKotlin` walks the whole module directory of every module on each Maven session of the editor, unless it finds a `.kt` file early. Suspected from code reading; not measured.

**Mechanism**

1. `afterProjectsRead` calls `hasKotlin(basedir, basedir, projects)` per module (`java/kotlin-bridge/maven/ai/openidea/kotlin/IsolatedOutput.java:58`, `:88-102`).
2. The recursion stops at the first `.kt` file. A pure Java module has none, so it walks everything except `target`, `build`, `out`, `bin`, `.git`, `node_modules`, `.openidea` and nested modules.
3. This happens on every editor Maven build, inside the Maven JVM; large non-source directories (`dist`, `venv`, `docs`, `.idea`, `data`) are walked each time.

**Expected vs actual**

- Expected: look only where Kotlin sources can be.
- Actual: the entire module directory is walked.

**Proposed fix**

Look only under the module's declared source roots (`project.getCompileSourceRoots()`, `src/main/kotlin`, `src/test/kotlin`).

**How to verify**

Not measured. Suggested: Maven build of a 200-module repository with a large `docs` folder, before and after; also `pnpm eval` and the Java `language_smoke` test as regression checks. Not run.

### Issue 5

Title: Kotlin bridge: library reconcile re-resolves real paths for every project on every POST_CHANGE

**Summary**

The Kotlin libraries listener schedules a reconcile after any Java element change in the workspace, and the reconcile canonicalizes paths for every project and item on each run. There is also no guard against a self-sustaining loop if a rebuilt classpath entry never compares equal to the stored one. Suspected from code reading; the loop was not observed.

**Mechanism**

1. The listener runs `reconcileJob.schedule(200)` on any `POST_CHANGE` (`java/kotlin-bridge/src/ai/openidea/kotlin/KotlinLibraries.java:50`).
2. `reconcile` (`:70-96`) loops over all Java projects and, for each project and desired item, calls `canonical(location)` and `canonical(URI.create(item.projectUri))`, which are `getCanonicalFile()` calls: 2 x P x K per event.
3. When nothing changed it still compares each project's raw classpath; during an import or save burst this repeats.
4. The comparison uses `Arrays.equals(original, updated)` on `IClasspathEntry`. If JDT ever normalizes a rebuilt entry so it differs from the stored one, `setRawClasspath` runs on every event and fires `POST_CHANGE` again, an endless 200 ms loop. No such case was found; nothing in the code stops it.

**Expected vs actual**

- Expected: unrelated events are cheap and cannot sustain themselves.
- Actual: filesystem work per project per event, no loop guard.

**Proposed fix**

Canonicalize desired URIs once when the snapshot is replaced (store a `Map<File, ProjectLibraries>`), and skip events whose delta has no classpath or project change.

**How to verify**

Not measured. Suggested: log the reconcile count and time during a Maven reimport of 300 modules, before and after; `pnpm eval` and Java `language_smoke` as regression checks. Not run.

### Issue 6

Title: Find Implementations builds a supertype hierarchy for every subtype that does not override the method

**Summary**

For a method request, each non-interface subtype without its own override triggers a new `newSupertypeHierarchy` build, although the full hierarchy is already available. Suspected from code reading; not measured.

**Mechanism**

1. For a method request the loop goes over `hierarchy.getAllSubtypes(type)` (`java/java-usages/src/ai/openidea/implementations/ImplementationsCommand.java:79-100`).
2. For a subtype without an override that is not an interface, `inherited` (`:109-120`) calls `type.newSupertypeHierarchy(monitor)`.
3. For a widely implemented interface (`Runnable`, `Comparable`, a service interface) this is one hierarchy build per non-overriding class (abstract and base classes in the chain).
4. `ImplementationTargetsCommand.find` does the same per target URI, but the target list is small.

**Expected vs actual**

- Expected: reuse the hierarchy already built.
- Actual: a new supertype hierarchy per non-overriding subtype.

**Proposed fix**

Use `hierarchy.getSuperclass` from the existing hierarchy for the lookup and keep one `MethodOverrideTester` per hierarchy.

**How to verify**

Not measured. Suggested: Find Implementations of an interface method with 500 implementors, before and after; `pnpm eval` (Java) for result parity and the Java `language_smoke` test. Not run.

### Issue 7

Title: A failing jdtls project command is retried for up to four minutes if its message contains "cannot find" or "no project"

**Summary**

`jdtls_project_command` treats any error whose lowercased message contains `cannot find` or `no project` as "project still importing" and retries for up to 240 s, delaying the real error for Run and Debug. Suspected from code reading; not reproduced.

**Mechanism**

1. `jdtls_project_command` (`crates/ide-lsp/src/jdtls.rs:1237-1258`) retries while `not_imported(&e)` holds and `IMPORT_WAIT` (240 s) has not passed, sleeping 1.5 s and calling `unconfigured_module` each time.
2. `not_imported` (`jdtls.rs:612-621`) matches substrings, including `cannot find` and `no project`.
3. A different jdtls failure with such wording (for example a JDK or class not found inside the command) is treated as "still importing", so Run and Debug hang for up to four minutes before the real error is shown.

**Expected vs actual**

- Expected: retry only while the project import is really running.
- Actual: retry on any message with these substrings.

**Proposed fix**

Match the exact jdtls messages for a missing project (full sentences), or check `server.java_ready` first and retry only while the import runs.

**How to verify**

Not run. Suggested: unit test of `not_imported` with `"Cannot find the main class"` (expected false).
