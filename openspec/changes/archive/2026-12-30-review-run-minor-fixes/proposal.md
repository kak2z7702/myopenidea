# Мелкие исправления установки инструментов

Тип — пакет мелких исправлений (стабильность и производительность). Все пункты severity low, номера прежние. Нашли статическим ревью по снимку main, ничего не собирали и не запускали. Каждый пункт можно оформить отдельным issue и закрыть отдельным PR.

## Проблема

4. Прерванная загрузка инструмента или JDK всегда начинается с нуля: staging-папка с частичным архивом удаляется, хотя `Http::download` умеет докачку.
5. Проверка обновлений инструментов запускает разом по потоку и процессу curl или npm на каждый установленный инструмент, а npm-запросы не реагируют на отмену.

Ниже по каждому пункту шаги, что меняем и текст issue.

### 4. Прерванная загрузка инструмента или JDK начинается с нуля

Подтверждено по коду; трафик и время не измеряли.

1. `Http::download` умеет докачивать частичный файл, если рядом лежит `.url` с тем же адресом (`crates/ide-tools/src/process.rs:944-1010`, `-C -`).
2. Оба важных вызова, релизы инструментов и JDK, кладут архив в `.staging-<name>/download`. Они удаляют staging-папку перед попыткой (`crates/ide-tools/src/lib.rs:1799`, `crates/ide-tools/src/jdk.rs:313`) и после любой ошибки (`crates/ide-tools/src/lib.rs:1802`, `crates/ide-tools/src/jdk.rs:334`).
3. Cancel тоже удаляет файл назначения (`crates/ide-tools/src/process.rs:1044-1048`).
4. Здесь расходится: сеть оборвалась на 90 % JDK примерно в 200 МБ или большого архива языкового сервера, и повтор качает всё заново. Код докачки из этих путей не достижим. Внутри одного вызова `curl --retry 2` спасает только от коротких сбоев.

Что меняем: держим архив в кеше загрузок, который переживает ошибку, например `root/.downloads/<хеш URL или sha>`, и удаляем его после успешной установки или по возрасту. Из staging удаляем только `pkg/`. На сетевой ошибке частичный файл оставляем; проверка `.url` уже не даст смешать источники. Удалять ли файл на Cancel — решим отдельно.

Критерий проверки: время и объём загрузки JDK, оборванной на 50 % и повторённой, до и после. Не измеряли.

Текст для GitHub issue:

Title: Interrupted tool and JDK downloads always restart from zero

**Summary**

`Http::download` supports resuming a partial file (`.url` sidecar plus `curl -C -`), but tool releases and JDK installs delete the staging folder that holds the partial archive before and after every attempt, so resume is never used.

**Mechanism**

1. `Http::download` resumes a partial file whose `.url` sidecar matches (`crates/ide-tools/src/process.rs:944-1010`).
2. `install_release` and `download_java` put the archive in `.staging-<name>/download` and run `remove_dir_all(staging)` before the attempt (`crates/ide-tools/src/lib.rs:1799`, `crates/ide-tools/src/jdk.rs:313`) and after any failure (`crates/ide-tools/src/lib.rs:1802`, `crates/ide-tools/src/jdk.rs:334`).
3. Cancelling also deletes `dest` (`crates/ide-tools/src/process.rs:1044-1048`).

**Expected vs actual**

- Expected: retrying after a network drop continues the partial download.
- Actual: the whole archive (for example a ~200 MB JDK) is downloaded again.

**Proposed fix**

Keep downloaded archives in a cache path that survives failure (for example `root/.downloads/<url-or-sha-hash>`), removed after a successful install or by age. Delete only `pkg/` from staging. Keep the partial file on network errors; the existing `.url` check prevents mixing sources.

**How to verify**

Before/after time and bytes for a JDK download killed at 50 % and retried. Not measured.

### 5. Проверка обновлений запускает всё разом и не отменяется

Веер и отсутствие отмены подтверждены по коду; нагрузку не измеряли.

1. `tools_updates` вызывает `Tools::updates`. Для каждого установленного release- или npm-инструмента он одновременно запускает поток в `thread::scope` (`crates/ide-tools/src/lib.rs:1897-1938`).
2. Каждый поток гоняет `curl` к GitHub, Open VSX или Maven, или `npm view <pkg> version` с таймаутом 60 секунд (`:1955-1988`). Комментарий в коде сам пишет, что холодный npm тратит несколько секунд на пакет и больше, когда их несколько параллельно.
3. Здесь расходится: при 20–30 установленных инструментах проверка разом запускает 20–30 процессов Node и curl. Это всплески CPU и памяти, возможно, пока пользователь печатает, и пачки запросов к GitHub, у которого анонимный лимит 60 в час (без входа через `gh`). С #10503 проверка запускается сама раз в день, раньше её запускали только со страницы настроек.
4. `run_quiet` не принимает `CancellationToken`, поэтому `cancel` (`:1929`) срабатывает только когда кончатся все npm-запросы, до 60 секунд. Фронтенд запрос и так не отменяет (`src/features/tools/store.ts:145-160`).

Что меняем: ограничиваем параллельность (например, 4 воркера на очередь); образец рядом, `list` уже работает на восьми воркерах (`lib.rs:1093-1108`). Замену на `npm outdated` не берём: она меняет выбор версии и запасной registry. Отмену npm-запросов тоже не берём, фронтенд её не шлёт. Учесть, что без сети ограничение растягивает проверку: таймаут npm — 60 секунд на запрос.

Критерий проверки: пиковое число процессов и общее время `tools_updates` со всеми установленными инструментами до и после. Не измеряли.

Текст для GitHub issue:

Title: Tool update check spawns one thread and one curl/npm process per installed tool at once; npm lookups ignore cancellation

**Summary**

`Tools::updates` starts a scoped thread per installed release/npm tool simultaneously; each runs `curl` or `npm view` (60 s timeout). npm lookups go through `run_quiet`, which has no cancellation.

**Mechanism**

1. `Tools::updates` spawns one thread per installed tool in `thread::scope` (`crates/ide-tools/src/lib.rs:1897-1938`).
2. Each thread runs a release lookup via curl or `npm view <pkg> version` via `run_quiet(c, 60s)` (`:1955-1988`).
3. With 20-30 tools installed, that is 20-30 concurrent Node/curl processes and a burst against the GitHub anonymous rate limit (60/h).
4. `cancel` (`:1929`) only takes effect after every npm lookup returns, up to 60 s. The frontend never cancels the request (`src/features/tools/store.ts:145-160`).

**Expected vs actual**

- Expected: a bounded, cancellable background check.
- Actual: unbounded fan-out; cancellation waits for all npm processes.

**Proposed fix**

Bound parallelism (for example 4 workers over a queue). Keep the version choice and registry fallback as they are.

**How to verify**

Peak process count and wall time of `tools_updates` with all tools installed, before and after. Not measured.

## Что меняем

По пункту на каждую находку выше, отдельными PR.

## Не меняется

- Команды IPC и их типы.
- Набор методов установки, источники пакетов, формат манифестов.

## Критерий проверки

По пункту — тест или замер, указанный в его разделе. Ничего из этого пока не писали, не запускали и не измеряли.

## Открытые вопросы

- Пункт 4: удалять ли частичный файл на Cancel? Пользователь, нажавший Cancel, может ожидать, что место освободится.

## Снято при сверке 2026-12-22

- Пункт 1 (EOF в `run_collect` и `run_quiet`): исправлено, PR #11602 (301f42bd1).
- Пункт 2 (kill по голому pid): исправлено, PR #11494 (af5621c9b).
- Пункт 3 (потомок держит запуск живым): исправлено, PR #11485 (718c14128). В `review-tracker.md` этот PR записан за пунктом 4, это ошибка: докачку архивов он не трогает.
- Пункт 6, вторая половина (гонка удаления с установкой): исправлено, PR #10503. Установка и удаление берут один `update_guard` (`crates/ide-tools/src/lib.rs:1157`, `:2005`). Параллельные установки разных npm-инструментов остались.
- Пункт 8 (присоединённая установка): исправлено, PR #11603 (29054b01b).

## Сверка 2026-12-24

Код читали на upstream/main 0fa5739f7, ничего не запускали.

- Пункт 6 (npm-папка) вынесен в `review-run-npm-prefix-lock`.
- Пункт 7 (coverage и профайлер без таймаута) не берём. Таймаута и отмены действительно нет (`probe` и `capture` в `crates/ide-run/src/wrap.rs`), но случая, когда проба зависает навсегда, мы не нашли. Долгими бывают честные пробы: `uv run` ставит зависимости, `cargo` через rustup скачивает toolchain. Таймаут прервал бы их, и IDE ответила бы «cargo-llvm-cov не установлен», а это неверно. Пользе мешает другое: пока идёт проба, на экране ничего нет. Задача в строке состояния с кнопкой Cancel помогла бы, но это новая функция с правкой двух команд IPC, а не исправление.

## Решение

- Решение: берём с поправкой. При apply разбить на отдельные PR по пунктам.
- Приоритет: P1, сложность L суммарно
- Порядок: пункты 4 и 5 правят `ide-tools/src/lib.rs`, там же `review-run-npm-prefix-lock`. Вести по очереди.

Пункты:

- 4. Докачка архивов: берём с поправкой, P2 / M. Хранить частичный файл отдельно при сетевой ошибке, удалять при явном Cancel. Учесть зеркало, SHA, очистку и конкуренцию.
- 5. Проверка обновлений: берём с поправкой, P1 / M. Ограничить число параллельных запросов, передать отмену в `run_quiet`, текущую семантику выбора версии, npm/pnpm и резервного registry сохранить. Возможны две попытки по 60 с.
