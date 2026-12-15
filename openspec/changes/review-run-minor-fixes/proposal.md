# Мелкие исправления запуска, терминала и установки инструментов

Тип — пакет мелких исправлений (стабильность и производительность). Все пункты severity low. Нашли статическим ревью по снимку main, ничего не собирали и не запускали. Каждый пункт можно оформить отдельным issue и закрыть отдельным PR.

## Проблема

1. `run_collect` и `run_quiet` в ide-tools ждут закрытия труб, а `run_quiet` не ставит процесс в свою группу. Установка или проба версии может висеть, пока внук держит stdout, а таймаут `run_quiet` не убивает внуков.
2. Запасной `kill(pid)` в `kill_tree` у запусков и в «жнеце» терминала бьёт по голому pid, который уже освобождён и может достаться чужому процессу.
3. Потомок, который продолжает писать после выхода основного процесса, держит запуск или вкладку терминала в состоянии «работает»: дедлайн дочитывания проверяется только по таймауту.
4. Прерванная загрузка инструмента или JDK всегда начинается с нуля: staging-папка с частичным архивом удаляется, хотя `Http::download` умеет докачку.
5. Проверка обновлений инструментов запускает разом по потоку и процессу curl или npm на каждый установленный инструмент, а npm-запросы не реагируют на отмену.
6. Установки в общий npm-префикс не сериализуются в бэкенде, а проверка «идёт ли установка» перед удалением — гонка.
7. Подготовка coverage и профайлера гоняет пробы инструментов без таймаута и без отмены.
8. Присоединённая установка может упасть с «install finished without a result», хотя установка ещё идёт.

Ниже по каждому пункту шаги, что меняем и текст issue.

### 1. `run_collect` / `run_quiet` ждут EOF труб

Подтверждено по коду; инструмент, который на практике оставляет такого потомка, мы не нашли.

1. `run_collect` (через него идёт `run_streamed`, то есть все установки npm, go, gem, dotnet, pip и шаги scaffold) запускает инструмент в своей группе, с трубами stdout и stderr и двумя потоками-читателями (`crates/ide-tools/src/process.rs:158-182`).
2. Главный цикл выходит только когда оба читателя дошли до EOF (`Disconnected`), и только тогда зовёт `try_wait` (`:184-206`).
3. Инструмент запускает фоновый процесс, который наследует stdout или stderr (демон из post-install, сервер сборки), и выходит.
4. Здесь расходится: трубы открыты, `Disconnected` не приходит, установка висит до Cancel, хотя инструмент завершился. В `ide-build` этот случай уже решён: после выхода процесса чтение прекращается через секунду тишины (`crates/ide-build/src/process.rs:249-314`, `OUTPUT_AFTER_EXIT`, `pipes_held`).
5. `run_quiet` (пробы версий, `go version -m`, `npm view`, `mise reshim`, проверки требований scaffold) запускает процесс без `own_group`, только через `prepare_tool` (`crates/ide-tools/src/process.rs:210-212`).
6. На таймауте он зовёт `kill_tree`. `signal_group` шлёт `kill(-pid)`, что не срабатывает, раз ребёнок не лидер группы (`crates/ide-core/src/process.rs:470-478`), и дальше убивается только прямой ребёнок.
7. Здесь расходится: внуки выживают. На успешном пути `out_t.join()` / `err_t.join()` (`crates/ide-tools/src/process.rs:236-237`) ждут, пока внук держит трубу, так что «таймаут» вызов не ограничивает.

Что меняем: `own_group` в `run_quiet`, как в `run_collect`; в обеих функциях правило из ide-build: после выхода процесса дочитываем короткое время и не ждём заблокированных читателей. Хорошо бы вынести в общий помощник в `ide_core::cli_process`.

Критерий проверки: тесты с `sh -c 'echo hi; (sleep 30) & exit 0'`: `run_streamed` и `run_quiet(cmd, 1s)` возвращаются примерно за 2 секунды. Сейчас ожидаем около 30 секунд. Не запускали.

Текст для GitHub issue:

Title: ide-tools `run_collect` / `run_quiet` block on pipe EOF after the tool exits; `run_quiet` timeout does not kill grandchildren

**Summary**

`run_collect` (behind `run_streamed`, used by npm/go/gem/dotnet/pip installs and scaffold steps) only reaps the child after both reader threads hit EOF. `run_quiet` spawns without its own process group, so its timeout kill cannot reach grandchildren, and it joins the reader threads after exit.

**Mechanism**

1. `run_collect` spawns the tool with `own_group` and piped stdout/stderr (`crates/ide-tools/src/process.rs:158-182`).
2. The loop exits only on `Disconnected` from both readers, then calls `try_wait` (`:184-206`).
3. If the tool leaves a background child that inherited a pipe and exits, `Disconnected` never arrives and the install hangs until cancelled. `ide-build` already handles this case (`crates/ide-build/src/process.rs:249-314`, `OUTPUT_AFTER_EXIT`, `pipes_held`).
4. `run_quiet` spawns without `own_group` (`crates/ide-tools/src/process.rs:210-212`); on timeout `kill_tree` sends `kill(-pid)`, which fails for a non-leader (`crates/ide-core/src/process.rs:470-478`), so only the direct child dies.
5. On success, `out_t.join()` / `err_t.join()` (`crates/ide-tools/src/process.rs:236-237`) block while any grandchild holds the pipe, so the timeout does not bound the call.

**Expected vs actual**

- Expected: both functions return shortly after the tool exits; `run_quiet` returns within its timeout.
- Actual: both can block for as long as a descendant keeps a pipe open.

**Proposed fix**

Use `own_group` in `run_quiet`. In both functions, stop reading a short quiet period after `try_wait` reports an exit and do not join readers that are still blocked (the `ide-build` rule). Ideally share one helper in `ide_core::cli_process`.

**How to verify**

Unit tests with `sh -c 'echo hi; (sleep 30) & exit 0'`: `run_streamed` and `run_quiet(cmd, 1s)` must return within about 2 seconds; today both are expected to take about 30 seconds. Not reproduced; we have not found a real tool that triggers it.

### 2. Запасной kill по голому pid

Путь в коде подтверждён; для вреда нужно переиспользование pid, на практике редко.

1. Процесс запуска выходит сам. Поток-ожидатель делает `child.wait()` и тем самым освобождает pid (`crates/ide-run/src/process.rs:754`).
2. Насос ещё до `EXIT_DRAIN` (500 мс) дочитывает вывод, а для остановленного запуска ждёт, пока жива группа. Только потом ставит `entry.exited = true` (`:1634-1641`, `:1713-1714`).
3. В это окно пользователь закрывает проект или выходит из приложения. `DetachedProcessKills::kill` или `kill_all` видят `exited == false` и зовут `kill_tree(entry, pid, true)` (`:1112-1121`, `:1155-1162`).
4. Если в группе никого не осталось, `kill(-pid, SIGKILL)` возвращает ESRCH, и запасная ветка шлёт `kill(pid, SIGKILL)` (`:1457-1470`).
5. Здесь расходится: этот pid запуску уже не принадлежит. Если ОС успела отдать его другому процессу (на macOS pid идут по кругу до 99 999, сборка порождает тысячи процессов), IDE убивает посторонний процесс того же пользователя.
6. Комментарий объясняет запасную ветку гонкой `setpgid`. Но `process_group(0)` из std делает `setpgid` в ребёнке до `exec`, так что пока лидер не пожат, группа существует. Запасная ветка срабатывает только когда группы уже нет.
7. «Жнец» терминала устроен так же: после `KILL_GRACE` шлёт `kill(-pid)` и `kill(pid)` с SIGKILL (`crates/ide-terminal/src/lib.rs:886-899`).

Что меняем: убираем запасной `kill(pid)` из `kill_tree`, или ставим в записи флаг «лидер пожат» (`AtomicBool` сразу после `child.wait()`) и после него не шлём сигналы по pid. То же в «жнеце» терминала.

Критерий проверки: ревью кода; детерминированный тест сложен. Не запускали.

Текст для GitHub issue:

Title: Run and terminal kill fallback may signal a reaped, reused pid

**Summary**

`kill_tree` in `ide-run` falls back to `kill(pid, sig)` when `kill(-pid, sig)` fails. That failure happens when the group is already gone, i.e. after the waiter reaped the leader, so the bare pid may belong to an unrelated process.

**Mechanism**

1. A run exits; the waiter's `child.wait()` reaps it (`crates/ide-run/src/process.rs:754`).
2. The pump drains output for up to `EXIT_DRAIN` and only then sets `entry.exited = true` (`:1634-1641`, `:1713-1714`).
3. Closing the project or quitting in that window calls `DetachedProcessKills::kill` / `kill_all`, which see `exited == false` and call `kill_tree(entry, pid, true)` (`:1112-1121`, `:1155-1162`).
4. `kill(-pid, SIGKILL)` returns ESRCH, and the fallback sends `kill(pid, SIGKILL)` (`:1457-1470`).
5. If the OS reused the pid, an unrelated process of the same user is killed. std's `process_group(0)` calls `setpgid` in the child before `exec`, so the "setpgid raced" case the comment mentions cannot occur while the leader is unreaped.
6. The terminal reaper has the same shape after `KILL_GRACE` (`crates/ide-terminal/src/lib.rs:886-899`).

**Expected vs actual**

- Expected: no signal is sent to a pid after its process has been reaped.
- Actual: a SIGKILL can go to a reused pid.

**Proposed fix**

Drop the bare-pid fallback in `kill_tree` (the group kill covers the live case), or record that the leader was reaped (an `AtomicBool` set right after `child.wait()`) and skip pid-based signals after that. Same for the terminal reaper.

**How to verify**

Code review; a deterministic test is hard. Not reproduced: it needs pid reuse inside a sub-second window.

### 3. Потомок с потоком вывода держит запуск или терминал «живым»

Подтверждено по коду, не воспроизводили.

1. Ожидатель шлёт `Msg::Exited`. Насос ставит `drain_deadline = now + EXIT_DRAIN`: 500 мс для запусков, 250 мс для терминалов (`crates/ide-run/src/process.rs:1636`, `crates/ide-terminal/src/lib.rs:1051`).
2. На следующих итерациях после дедлайна ожидание становится нулевым, но `recv_timeout(0)` возвращает `Ok(Data)`, если в очереди есть чанк.
3. Дедлайн проверяется только в ветке `Err(Timeout)` (`crates/ide-run/src/process.rs:1638-1641`, `crates/ide-terminal/src/lib.rs:1054-1057`). Цикл кончается, только если очередь пуста ровно в момент опроса.
4. Здесь расходится: осиротевший потомок, который продолжает писать (фоновый генератор, хвост лога, запущенный скриптом через `&`, болтливый dev-сервер), держит трубу или PTY. Читатели не дают очереди опустеть, насос не доходит до `Timeout`. Запуск никогда не шлёт `RunExited`, UI показывает его работающим, а `has_live_runs` мешает выходу из приложения. Вкладка терминала не закрывается после `exit`.

Что меняем: в начале каждой итерации (или в ветке `Ok(Data)`) выходим, если `drain_deadline.is_some_and(|d| Instant::now() >= d)`. Для запусков после цикла оставляем правило «ждём группу, если запуск останавливают».

Критерий проверки: тест с `sh -c '(yes) & exit 0'` в менеджерах запусков и терминалов: `RunExited` / `TerminalExited` приходит примерно за 2 секунды. Сейчас ожидаем, что не приходит. Не запускали. Для терминала не проверяли, получит ли такой потомок SIGHUP при закрытии сессии раньше, чем это станет заметно.

Текст для GitHub issue:

Title: A descendant that keeps writing after the main process exits keeps a run or terminal "running"

**Summary**

The run and terminal output pumps check the post-exit drain deadline only when `recv_timeout` times out. A descendant that keeps producing output keeps the queue non-empty, so the pump never finishes.

**Mechanism**

1. On `Msg::Exited` the pump sets `drain_deadline = now + EXIT_DRAIN` (`crates/ide-run/src/process.rs:1636`; `crates/ide-terminal/src/lib.rs:1051`).
2. After the deadline the wait is 0, but `recv_timeout(0)` still returns `Ok(Data)` whenever a chunk is queued.
3. The deadline is checked only in the `Err(Timeout)` arm (`crates/ide-run/src/process.rs:1638-1641`; `crates/ide-terminal/src/lib.rs:1054-1057`).
4. An orphaned descendant that keeps writing to the inherited pipe/PTY (a background producer, a log tailer started with `&`, a chatty dev server) keeps the readers feeding the queue, so `Timeout` never happens.

**Expected vs actual**

- Expected: `RunExited` / `TerminalExited` shortly after the main process exits.
- Actual: never sent; the run stays "running" (and `has_live_runs` affects the quit prompt), the terminal tab stays open after `exit`.

**Proposed fix**

At the top of each loop iteration (or in the `Ok(Data)` arm), break when `drain_deadline.is_some_and(|d| Instant::now() >= d)`. Keep the existing "wait for the group while stopping" rule for runs after the loop.

**How to verify**

Unit tests with `sh -c '(yes) & exit 0'` in both managers: the exit event must arrive within about 2 seconds. Expected to fail today. Found by code reading; not reproduced.

### 4. Прерванная загрузка инструмента или JDK начинается с нуля

Подтверждено по коду; трафик и время не измеряли.

1. `Http::download` умеет докачивать частичный файл, если рядом лежит `.url` с тем же адресом (`crates/ide-tools/src/process.rs:801-861`, `-C -`).
2. Оба важных вызова, релизы инструментов и JDK, кладут архив в `.staging-<name>/download`. Они удаляют staging-папку перед попыткой (`crates/ide-tools/src/lib.rs:1724`, `crates/ide-tools/src/jdk.rs:313`) и после любой ошибки (`crates/ide-tools/src/lib.rs:1727`, `crates/ide-tools/src/jdk.rs:334`).
3. Cancel тоже удаляет файл назначения (`crates/ide-tools/src/process.rs:896-899`).
4. Здесь расходится: сеть оборвалась на 90 % JDK примерно в 200 МБ или большого архива языкового сервера, и повтор качает всё заново. Код докачки из этих путей не достижим. Внутри одного вызова `curl --retry 2` спасает только от коротких сбоев.

Что меняем: держим архив в кеше загрузок, который переживает ошибку, например `root/.downloads/<хеш URL или sha>`, и удаляем его после успешной установки или по возрасту. Из staging удаляем только `pkg/`. На сетевой ошибке частичный файл оставляем; проверка `.url` уже не даст смешать источники. Удалять ли файл на Cancel — решим отдельно.

Критерий проверки: время и объём загрузки JDK, оборванной на 50 % и повторённой, до и после. Не измеряли.

Текст для GitHub issue:

Title: Interrupted tool and JDK downloads always restart from zero

**Summary**

`Http::download` supports resuming a partial file (`.url` sidecar plus `curl -C -`), but tool releases and JDK installs delete the staging folder that holds the partial archive before and after every attempt, so resume is never used.

**Mechanism**

1. `Http::download` resumes a partial file whose `.url` sidecar matches (`crates/ide-tools/src/process.rs:801-861`).
2. `install_release` and `download_java` put the archive in `.staging-<name>/download` and run `remove_dir_all(staging)` before the attempt (`crates/ide-tools/src/lib.rs:1724`, `crates/ide-tools/src/jdk.rs:313`) and after any failure (`crates/ide-tools/src/lib.rs:1727`, `crates/ide-tools/src/jdk.rs:334`).
3. Cancelling also deletes `dest` (`crates/ide-tools/src/process.rs:896-899`).

**Expected vs actual**

- Expected: retrying after a network drop continues the partial download.
- Actual: the whole archive (for example a ~200 MB JDK) is downloaded again.

**Proposed fix**

Keep downloaded archives in a cache path that survives failure (for example `root/.downloads/<url-or-sha-hash>`), removed after a successful install or by age. Delete only `pkg/` from staging. Keep the partial file on network errors; the existing `.url` check prevents mixing sources.

**How to verify**

Before/after time and bytes for a JDK download killed at 50 % and retried. Not measured.

### 5. Проверка обновлений запускает всё разом и не отменяется

Веер и отсутствие отмены подтверждены по коду; нагрузку не измеряли.

1. `tools_updates` вызывает `Tools::updates`. Для каждого установленного release- или npm-инструмента он одновременно запускает поток в `thread::scope` (`crates/ide-tools/src/lib.rs:1807-1841`).
2. Каждый поток гоняет `curl` к GitHub, Open VSX или Maven, или `npm view <pkg> version` с таймаутом 60 секунд (`:1858-1880`). Комментарий в коде сам пишет, что холодный npm тратит несколько секунд на пакет и больше, когда их несколько параллельно.
3. Здесь расходится: при 20–30 установленных инструментах проверка разом запускает 20–30 процессов Node и curl. Это всплески CPU и памяти, возможно, пока пользователь печатает, и пачки запросов к GitHub, у которого анонимный лимит 60 в час.
4. `run_quiet` не принимает `CancellationToken`, поэтому `cancel` (`:1837`) срабатывает только когда кончатся все npm-запросы, до 60 секунд. Фронтенд запрос и так не отменяет (`src/features/tools/store.ts:145-160`).

Что меняем: ограничиваем параллельность (например, 4 воркера на очередь); npm-инструменты проверяем одним `npm outdated --json --prefix <root>` (все они в одном префиксе; применимость к pnpm не проверяли); npm-запросы делаем отменяемыми.

Критерий проверки: пиковое число процессов и общее время `tools_updates` со всеми установленными инструментами до и после. Не измеряли.

Текст для GitHub issue:

Title: Tool update check spawns one thread and one curl/npm process per installed tool at once; npm lookups ignore cancellation

**Summary**

`Tools::updates` starts a scoped thread per installed release/npm tool simultaneously; each runs `curl` or `npm view` (60 s timeout). npm lookups go through `run_quiet`, which has no cancellation.

**Mechanism**

1. `Tools::updates` spawns one thread per installed tool in `thread::scope` (`crates/ide-tools/src/lib.rs:1807-1841`).
2. Each thread runs a release lookup via curl or `npm view <pkg> version` via `run_quiet(c, 60s)` (`:1858-1880`).
3. With 20-30 tools installed, that is 20-30 concurrent Node/curl processes and a burst against the GitHub anonymous rate limit (60/h).
4. `cancel` (`:1837`) only takes effect after every npm lookup returns, up to 60 s. The frontend never cancels the request (`src/features/tools/store.ts:145-160`).

**Expected vs actual**

- Expected: a bounded, cancellable background check.
- Actual: unbounded fan-out; cancellation waits for all npm processes.

**Proposed fix**

Bound parallelism (for example 4 workers over a queue). Check npm tools in one process with `npm outdated --json --prefix <root>`. Make npm lookups cancellable (`run_collect` or a cancellable `run_quiet`).

**How to verify**

Peak process count and wall time of `tools_updates` with all tools installed, before and after. Not measured.

### 6. Установки в общий npm-префикс не сериализуются в бэкенде

Пробел в бэкенде подтверждён; чтобы его задеть, нужны два окна или вызов не из UI. Не воспроизводили.

1. Окно A ставит `typescript-language-server`, окно B — `vscode-langservers-extracted`. Или MCP / удалённый клиент ставит, пока ставит Settings. Ключи `install_slot` разные (ключ — имя инструмента, `crates/ide-tools/src/lib.rs:845-847`, `:1101-1105`), и каждая установка получает свой слот.
2. Обе гоняют `npm install --prefix <tools root>` одновременно на одних `package.json`, `package-lock.json` и `node_modules` (`:1195-1221`).
3. Здесь расходится: npm не блокирует префикс. Параллельные установки известны ошибками ENOTEMPTY / EEXIST или lock-файлом без одного из пакетов, и следующий старт другого языкового сервера падает.
4. Отдельно: `uninstall_for_runtime` проверяет `INSTALLING` без блокировки и потом берёт отдельный guard (`:1904-1908`). Установка, начатая сразу после проверки, идёт, пока `remove_dir_all` или `npm uninstall` удаляют ту же папку.
5. Очередь `DOWNLOAD_QUEUE` во фронтенде сериализует установки только внутри JS-состояния одного окна (`src/features/tools/store.ts:213-214`).

Что меняем: общий для префикса `Mutex` вокруг `install_npm` и npm-ветки удаления; установка и удаление одного ключа берут один guard, чтобы проверка и действие шли под одной блокировкой.

Критерий проверки: интеграционный тест с фальшивым `npm`, который спит и пишет метку: два одновременных `install` разных npm-инструментов не пересекаются. Не запускали.

Текст для GitHub issue:

Title: Concurrent installs into the shared npm tools prefix are not serialized in the backend; uninstall-while-installing check is racy

**Summary**

All npm tools install into one prefix, but backend install slots are keyed per tool, so two different npm tools can run `npm install --prefix <root>` concurrently. The uninstall check against `INSTALLING` is a separate step from taking the guard.

**Mechanism**

1. Two windows (or an MCP/remote client and Settings) install different npm tools; their `install_slot` keys differ (`crates/ide-tools/src/lib.rs:845-847`, `:1101-1105`).
2. Both run `npm install --prefix <tools root>` on the same `package.json` / lock file / `node_modules` (`:1195-1221`).
3. npm does not lock the prefix; concurrent installs can fail with ENOTEMPTY/EEXIST or leave a lock file missing one package.
4. `uninstall_for_runtime` checks `INSTALLING` and then takes a separate `InstallGuard` (`:1904-1908`), so an install can start between check and delete.
5. The frontend `DOWNLOAD_QUEUE` serializes installs only within one window (`src/features/tools/store.ts:213-214`).

**Expected vs actual**

- Expected: npm prefix operations never overlap; uninstall and install of the same tool are mutually exclusive.
- Actual: both can overlap when requests come from more than one window or client.

**Proposed fix**

Add a prefix-wide lock held around `install_npm` and the npm uninstall branch. Make install and uninstall of the same key use one shared guard so the check and the action happen under the same lock.

**How to verify**

Integration test with a fake `npm` that sleeps and writes a marker: two concurrent `install` calls for different npm tools must not overlap. Not reproduced; test not written yet.

### 7. Пробы coverage и профайлера без таймаута и отмены

Отсутствие таймаута и отмены подтверждено; реальное зависание — предположение.

1. Пользователь выбирает «Run with Coverage». `coverage_prepare` запускает `ide_coverage::prepare` в `blocking` без `RequestId` (`crates/ide-host/src/ops/coverage.rs:31-35`).
2. `prepare` зовёт `wrap::probe` / `wrap::capture`, а они ждут инструмент через `.status()` / `.output()` без ограничения (`crates/ide-run/src/wrap.rs:104-127`). Так идут `cargo [+toolchain] llvm-cov --version` и `python -m coverage --version` (`crates/ide-coverage/src/plan.rs:171`, `:384`), `dotnet msbuild -getProperty … -getItem …` (`crates/ide-coverage/src/dotnet.rs:64-75`) и `python -c import memray` в профайлере (`crates/ide-profiler/src/plan.rs:266`).
3. Здесь расходится: `cargo +nightly llvm-cov --version` без установленного toolchain может заставить rustup сначала скачать toolchain (зависит от версии rustup и настройки auto-install, не проверяли), а `dotnet msbuild` на решении может гонять NuGet restore или ждать MSBuild-сервер. Всё это время действие coverage ничего не показывает и его нельзя отменить. Зависший инструмент навсегда занимает поток blocking-пула.
4. Рядом уже сделано правильно: `crates/ide-run/src/dotnet.rs:402` оборачивает такой же `msbuild -getProperty` в таймаут 30 секунд с `kill_on_drop`, а `crates/ide-run/src/xcode.rs:617` использует `ide_core::cli_process::CliTool::run`.

Что меняем: даём `probe` / `capture` таймаут (например, 30 секунд для проб версий и 60 для вычисления msbuild) и необязательный `CancellationToken` через `CliTool::run`; добавляем `RequestId` в `coverage_prepare`, чтобы UI мог отменить.

Критерий проверки: юнит-тест с фальшивым `cargo`, который спит 120 секунд: `prepare` возвращает «missing/failed» в пределах таймаута. Не запускали.

Текст для GitHub issue:

Title: Coverage and profiler preparation run tool probes without a timeout or cancellation

**Summary**

`ide_run::wrap::probe` / `capture` wait for the probed tool with no bound, and `coverage_prepare` has no `RequestId`, so a slow or stuck probe blocks "Run with Coverage" with no way to cancel and holds a blocking-pool thread.

**Mechanism**

1. `coverage_prepare` runs `ide_coverage::prepare` on `blocking`, without a `RequestId` (`crates/ide-host/src/ops/coverage.rs:31-35`).
2. `prepare` calls `wrap::probe` (`.status()`) / `wrap::capture` (`.output()`) with no timeout (`crates/ide-run/src/wrap.rs:104-127`) for `cargo [+toolchain] llvm-cov --version`, `python -m coverage --version` (`crates/ide-coverage/src/plan.rs:171`, `:384`), `dotnet msbuild -getProperty … -getItem …` (`crates/ide-coverage/src/dotnet.rs:64-75`); the profiler does the same for `python -c import memray` (`crates/ide-profiler/src/plan.rs:266`).
3. Potentially slow cases: rustup installing a missing toolchain on `cargo +nightly` (depends on rustup version/auto-install settings, not checked); `dotnet msbuild` running a restore or waiting on an MSBuild server.
4. `crates/ide-run/src/dotnet.rs:402` already bounds the same `msbuild -getProperty` call with a 30 s timeout and `kill_on_drop`; `crates/ide-run/src/xcode.rs:617` uses `ide_core::cli_process::CliTool::run`.

**Expected vs actual**

- Expected: probes are bounded and the user can cancel preparation.
- Actual: unbounded wait, no feedback, no cancel.

**Proposed fix**

Give `probe` / `capture` a timeout (for example 30 s for version probes, 60 s for msbuild evaluation) and an optional `CancellationToken` via `CliTool::run`. Add a `RequestId` to `coverage_prepare` so the UI can cancel it.

**How to verify**

Unit test with a fake `cargo` that sleeps 120 s: `prepare` must return "missing/failed" within the timeout. Not reproduced; a real hang is suspected, not observed.

### 8. Присоединённая установка падает с «install finished without a result»

Логика подтверждена по коду; нужно, чтобы присоединившийся отстал больше чем на 256 событий. Не воспроизводили.

1. Окно B жмёт Install на инструменте, который уже ставит окно A. `join_install` подписывается каналом на 256 событий и пересылает каждое через `emit` (отправка в IPC-канал) (`crates/ide-tools/src/lib.rs:310-332`).
2. Владелец быстро пишет строки: `npm install --loglevel=http` печатает строку на каждый запрос. `emit` окна B отстаёт, очередь заполняется.
3. `broadcast` видит, что `try_send` не прошёл (Full), и выкидывает отправителя B из `listeners` (`:242-244`).
4. Здесь расходится: B вычитывает 256 событий из буфера, `recv_timeout` возвращает `Disconnected`. Код считает, что это `finish` очистил слушателей, и выходит из цикла (`:332`). Но `result` ещё не стоит, и B возвращает `Err(internal("install finished without a result"))` (`:345`), а установка идёт дальше и потом успешно кончается.

Что меняем: на `Disconnected` не считаем установку законченной, а дальше опрашиваем `slot.result` с текущим шагом 100 мс и проверкой отмены, пока результат не появится. Или `broadcast` для полного слушателя пропускает событие, а не выкидывает слушателя: потеряем строки лога, но сохраним результат.

Критерий проверки: юнит-тест: владелец быстро шлёт 1000 событий, `emit` присоединившегося спит 1 мс на событие, присоединившийся получает `Ok` владельца. Не запускали.

Текст для GitHub issue:

Title: A joined tool install can fail with "install finished without a result" while the install is still running

**Summary**

`InstallSlot::broadcast` drops a listener whose 256-slot queue is full. The joiner then sees `Disconnected`, assumes `finish` ran, and returns an internal error because `result` is not set yet.

**Mechanism**

1. A second window joins a running install; `join_install` subscribes with `sync_channel(256)` and forwards events through `emit` (`crates/ide-tools/src/lib.rs:310-332`).
2. The owner emits lines quickly (for example `npm install --loglevel=http`); the joiner's queue fills.
3. `broadcast` calls `retain(|tx| tx.try_send(..).is_ok())` and drops the full listener (`:242-244`).
4. The joiner drains the buffer, gets `Disconnected`, breaks (`:332`), and returns `Err(internal("install finished without a result"))` (`:345`) while the install continues and later succeeds.

**Expected vs actual**

- Expected: the joiner gets the owner's result.
- Actual: the joiner fails with an internal error.

**Proposed fix**

On `Disconnected`, keep polling `slot.result` (existing 100 ms tick and cancel check) until it is set. Alternatively, have `broadcast` skip the event for a full listener instead of dropping it (losing log lines but keeping the result).

**How to verify**

Unit test: the owner emits 1,000 events quickly, the joiner's `emit` sleeps 1 ms per event, and the joiner must get the owner's `Ok`. Not reproduced; test not written yet.

## Что меняем

По пункту на каждую находку выше, отдельными PR. Общих изменений между пунктами нет, кроме того, что пункты 1 и 7 оба тянут к общему помощнику запуска процесса с таймаутом в `ide_core::cli_process`.

## Не меняется

- Команды IPC и их типы, кроме добавления `RequestId` в `coverage_prepare` (пункт 7), после которого надо перегенерировать `src/bindings.ts`.
- Набор методов установки, источники пакетов, формат манифестов.
- Видимое поведение запусков и терминалов в обычном случае, когда потомков нет.

## Критерий проверки

По пункту — тест или замер, указанный в его разделе. Ничего из этого пока не писали, не запускали и не измеряли.

## Открытые вопросы

- Пункт 4: удалять ли частичный файл на Cancel? Пользователь, нажавший Cancel, может ожидать, что место освободится.
- Пункт 5: подходит ли `npm outdated --prefix` для pnpm, который тоже поддерживается как менеджер, не проверяли.
- Пункт 7: правильные значения таймаутов для msbuild на больших решениях не измеряли.
- Пункт 2: стоит ли проверить остальные места с `kill(pid)` в репо (ide-build, ide-android, ide-flutter), не проверяли.

## Решение

- Решение: берём с поправкой. При apply разбить на отдельные PR по пунктам.
- Приоритет: P1, сложность L суммарно
- Что поправить в proposal перед apply: утверждение об отсутствии пересечений между пунктами неверно (см. порядок). `ide-core/cli_process.rs:139–156` повторяет дефект пункта 1, простое использование `CliTool::run` в пункте 7 его не решает. Образец `ide-build/process.rs:249–314` ждёт только период тишины, при непрерывном выводе этого мало. Для пункта 7 обязательны UI-выделенный `RequestId`, `cancel_request`, `#[command]` для coverage и `#[desktop_command]` для profiler, перегенерация bindings, при новых строках каталоги en и zh.
- Порядок и зависимости: `ide-tools/process.rs`: пункт 1, потом 5. `ide-core/cli_process.rs`: пункт 1, потом 7. `ide-run/process.rs` и `ide-terminal/lib.rs`: пункт 3, потом 2, потом `review-run-reattach-keeps-output-taps`. `InstallSlot` и `join_install`: пункт 8, потом 6, потом `review-run-tool-reinstall-keeps-old-copy`. Пункт 7 пересекается с `review-debug-profile-collect-cancel` (`src-tauri/src/commands/profiler.rs`, `src/features/profiler/executor.ts`, bindings: согласовать жизненный цикл `RequestId`) и с `review-debug-coverage-import-unbounded-ranges` (`ide-host/ops/coverage.rs`, параллельно можно). Работа с `kill_tree_of` на Windows согласовать с `review-debug-minor-fixes`. Вторая волна.
- Не проверено: эквивалентность `npm outdated` в пункте 5, значения таймаутов на крупных решениях, реальное поражение чужого процесса в пункте 2.

Пункты:

- 1. EOF в `run_collect` / `run_quiet`: берём с поправкой, P1 / M. Завершение проверять независимо от потока данных, ввести абсолютный дедлайн дочитывания. `run_quiet` не создаёт группу и делает неограниченный `join`.
- 2. Повторно использованный PID: берём с поправкой, P2 / M. Убрать небезопасный fallback (в терминале после 1500 мс посылаются оба сигнала), учесть смену PID в `run_followup`. Один `AtomicBool` гонку не закрывает. Риск высокий.
- 3. Непрерывный вывод потомка: берём, P1 / S. Проверять время независимо от результата чтения, сохранить финальный flush, освобождение бюджета терминала и ожидание группы при Stop.
- 4. Докачка архивов: берём с поправкой, P2 / M. Хранить частичный файл отдельно при сетевой ошибке, удалять при явном Cancel. Учесть зеркало, SHA, очистку и конкуренцию.
- 5. Проверка обновлений: берём с поправкой, P1 / M. Ограничить число параллельных запросов, передать отмену в `run_quiet`, текущую семантику выбора версии, npm/pnpm и резервного registry сохранить. Возможны две попытки по 60 с.
- 6. Общий npm-префикс: берём, P1 / M. Нужны взаимное исключение install/uninstall одного ключа и сериализация изменений общего префикса, включая pnpm. Глобальную блокировку карты во время установки не держать.
- 7. Coverage / profiler: берём с поправкой, P1 / M. `.status()` и `.output()` в `wrap.rs` не ограничены. Добавить дедлайн и отмену в оба пути, включая desktop-команду профайлера. Подтверждено зависание операции, не UI-потока.
- 8. Потеря результата присоединённой установки: берём, P2 / S. При `TrySendError::Full` сохранять подписчика, пропуская событие, удалять только при `Disconnected`.
