# Мелкие находки сквозного ревью: кэши без вытеснения и холодный старт фронтенда

Тип — производительность (память и старт). Находки статического ревью снимка main (отчёт 12, пункты 12-6 и 12-7). Мы ничего не собирали, не запускали и не замеряли. Каждый пункт можно брать в работу и отправлять отдельным issue.

## Проблема

1. Кэши на весь процесс бэкенда, которые только растут (12-6).
   1. Пользователь открывает .NET-сборку из `bin/Debug` проекта. `list_types` кладёт ответ ILSpy в статический `TYPES` с ключом «путь, время изменения, размер» (`crates/ide-host/src/ops/assembly.rs:107-116,136-160`).
   2. Пользователь пересобирает проект и снова открывает ту же сборку. Время изменения другое, поэтому `list_types` вставляет новую запись. Здесь расходится: старую запись по тому же пути никто не удаляет, и после каждой пересборки в кэше остаётся ещё один полный список типов. У сборок фреймворка их тысячи.
   3. `pytest_fixtures::module_of` (`crates/ide-host/src/ops/pytest_fixtures.rs:705-723`) хранит разобранный модуль для каждого прочитанного с диска тестового файла и `conftest.py` в статической карте на все проекты. Ключ — путь, так что запись по тому же файлу заменяется, но размер карты ничем не ограничен и при закрытии проекта она не чистится.
   4. `LAST_ROWS` и `STATUS_FAILURES` (`crates/ide-host/src/ops/vcs.rs:84-91`, запись на строках 161-172 и 179) держат последние строки статуса и последнюю ошибку каждой рабочей копии SVN и Perforce, открытой в процессе. После закрытия окна проекта они остаются.
   5. Для сравнения, кэш иконок JVM (`crates/ide-host/src/ops/jvm_icons.rs:72-95`) чистится при достижении `MAX_CACHE`.

   Где именно проблема: три статических кэша живут столько же, сколько процесс, и у них нет ни лимита, ни очистки при закрытии проекта. Насколько они вырастают за долгую сессию, мы не замеряли.

2. Холодный старт фронтенда грузит все фичи сразу (12-7). Это наводка, а не подтверждённая проблема: размер бандла и время разбора мы не замеряли.
   1. Окно рабочей области `src/main.tsx:21` динамически импортирует `./workbenchBoot`, а тот статически импортирует `src/features/index.ts` (`src/workbenchBoot.ts:1`).
   2. `src/features/index.ts` статически импортирует `activate` всех фич, около 60 модулей (`src/features/index.ts:7-70`): базы данных, профайлер, ноутбуки, Rails, Unity, ASP.NET, Logcat, JNI, GraphQL и другие.
   3. По статическому обходу графа импортов (только `import ... from` и `export ... from`, без `import type` и `import()`) от `workbenchBoot.ts` достижимо около 2 050 модулей, среди них ядро CodeMirror, `@codemirror/merge`, `@codemirror/lang-java`, `@codemirror/lang-javascript` и `marked` (через `src/features/agents/readAloud.ts:7`). Тяжёлые просмотрщики (Mermaid, KaTeX, TipTap) уже вынесены в `import()`. В `vite.config.ts` для сборки нет `manualChunks` (`vite.config.ts:140-145`).
   4. Здесь может расходиться: каждая `activate()` выполняется до первого кадра проекта, и фичи, которые этому проекту не нужны, всё равно разбираются и выполняются в WebKit на старте. Какую долю времени старта это занимает, мы не знаем.

   Где именно проблема: если она есть, то в статическом импорте всех фич в `features/index.ts`. Сначала её нужно подтвердить замером.

## Что меняем

1. Кэши (12-6):
   - `TYPES` в `assembly.rs`: ключ — только путь, а время изменения и размер храним в значении. Новая версия файла заменяет старую запись.
   - Кэш pytest: ограничиваем размер, как в `jvm_icons` (очистка при лимите), или переносим кэш в `Project`, чтобы он уходил вместе с проектом.
   - `LAST_ROWS` и `STATUS_FAILURES`: удаляем корни рабочих копий проекта при его закрытии или переносим эти карты в `Project`.
2. Холодный старт (12-7):
   - Сначала замеряем. Метки старта уже есть: `markStartup("script")` и `markStartup("features")` в `src/workbenchBoot.ts:13,39`, итог пишется в лог строкой `startup: ...` после первого кадра (`src/platform/startupTiming.ts`). Снимаем их на релизной сборке, плюс таймлайн WebKit первого кадра.
   - Если выполнение модулей заметно, редкие фичи регистрируют действия и вклады из маленькой «заглушки», а остальное подгружают через `import()` при первом использовании. Похожий механизм уже есть для мобильного режима (`setDeferredFeatures` в `src/workbenchBoot.ts:35`). `marked` в `readAloud.ts` грузим лениво.
   - Если замер покажет, что выигрыш мал, закрываем пункт без правок.

## Не меняется

1. Кэши: результаты `list_types`, фикстуры pytest и показ последнего статуса рабочей копии, которая сейчас не отвечает, внутри открытого проекта.
2. Старт: набор действий, горячих клавиш, окон инструментов и пунктов статус-бара, порядок установки обработчиков клавиш (терминал ставит свои до глобального диспетчера, `src/workbenchBoot.ts:34-38`).

## Критерий проверки

1. Кэши:
   - Юнит-тест `list_types` с поддельным ILSpy: три вызова для одного пути с разным временем изменения, в кэше одна запись.
   - Тест кэша pytest: после лимита карта не растёт (или после закрытия проекта она пуста, если переносим в `Project`).
   - Тест `merged_status`: после закрытия проекта в `LAST_ROWS` и `STATUS_FAILURES` нет его корней.
   - Память процесса не замеряли и в критерий не берём.
2. Старт: строка `startup: ...` из лога до и после на одной машине, на релизной сборке, по нескольку запусков. Плюс e2e-смоук, что все действия и окна инструментов на месте.

## Открытые вопросы

1. Кэши: показывать ли после повторного открытия проекта строки статуса, оставшиеся с прошлого раза, если рабочая копия сейчас не отвечает? Сейчас, судя по коду, они покажутся, потому что `LAST_ROWS` живёт весь процесс. Не проверяли.
2. Старт: число модулей получено скриптом по исходникам, а не по собранному бандлу. Сколько из них попадает в один чанк и сколько времени уходит на разбор, мы не проверяли.

## Текст для GitHub issue

### Пункт 1

Title: Process-wide caches for assembly types, pytest modules and VCS status never evict

**Summary**

Three process-lifetime static caches in `ide-host` have no size limit and are not cleared when a project closes, so in a long session they only grow. Found by static review; memory growth not measured.

**Mechanism**

1. `list_types` caches ILSpy output in `TYPES`, keyed by (path, mtime, length) (`crates/ide-host/src/ops/assembly.rs:107-116,136-160`). Every rebuild of a project assembly changes the mtime and adds a new entry; the entry for the old mtime is never removed.
2. `pytest_fixtures::module_of` caches a parsed module for every test/conftest file read from disk, in a static map shared by all projects, with no cap and no removal on project close (`crates/ide-host/src/ops/pytest_fixtures.rs:705-723`). Entries are keyed by path, so one file does not accumulate versions, but the number of files is unbounded.
3. `LAST_ROWS` and `STATUS_FAILURES` (`crates/ide-host/src/ops/vcs.rs:84-91`, written at 161-172 and 179) keep the last status rows and the last failure of every SVN/Perforce working copy ever opened in the process, after its window is closed.
4. For comparison, `crates/ide-host/src/ops/jvm_icons.rs:72-95` clears its cache at `MAX_CACHE`.

**Expected vs actual**

- Expected: cache size is bounded, and per-project data goes away with the project.
- Actual: all three grow for the lifetime of the process.

**Proposed fix**

- `TYPES`: key by path only, store the stamp in the value, replace on change.
- pytest cache: cap it like `jvm_icons`, or move it into `Project`.
- `LAST_ROWS` / `STATUS_FAILURES`: drop a project's roots when it closes, or move them into `Project`.

**How to verify**

- Unit test for `list_types` with a fake ILSpy: three calls for the same path with different mtimes leave one entry.
- Tests that the pytest cache stays bounded and that closing a project removes its VCS roots.
- Process memory not measured.

### Пункт 2

Title: Measure the cost of activating every feature eagerly at workbench startup

**Summary**

`src/features/index.ts` statically imports the `activate` function of every feature (about 60), so a workbench window parses and evaluates all of them before the first project frame, including features that are rare for a given project (Unity, Rails, ASP.NET, Logcat, JNI, ...). This is a lead from static review, not a confirmed problem: bundle size and parse/evaluation time were not measured.

**Mechanism**

1. `src/main.tsx:21` dynamically imports `./workbenchBoot`, which statically imports `src/features/index.ts` (`src/workbenchBoot.ts:1`).
2. `src/features/index.ts:7-70` statically imports every feature's `activate`.
3. A static walk of the import graph from `src/workbenchBoot.ts` (following `import ... from` / `export ... from`, skipping `import type` and `import()`) reaches about 2,050 modules, including CodeMirror core, `@codemirror/merge`, `@codemirror/lang-java`, `@codemirror/lang-javascript` and `marked` (via `src/features/agents/readAloud.ts:7`). Heavy viewers (Mermaid, KaTeX, TipTap) are already lazy. `vite.config.ts:140-145` sets no `manualChunks`.
4. Every `activate()` runs before the first project frame.

**Expected vs actual**

- Expected: startup evaluates only what the first frame needs, if the eager part turns out to be significant.
- Actual: unknown share of startup time; needs measurement.

**Proposed fix**

1. Measure first: the existing `startup: ...` log line (`markStartup("script")` / `markStartup("features")` in `src/workbenchBoot.ts`, logged by `src/platform/startupTiming.ts`) on a release build, plus a WebKit timeline of the first frame.
2. If module evaluation is significant: let rarely used features register actions and contributions from a small eager stub and load the rest with `import()` on first use (a similar deferral already exists for the phone layout, `setDeferredFeatures`), and lazy-load `marked` in `readAloud.ts`.
3. If the gain is small, close this issue without changes.

**How to verify**

- Before/after `startup: ...` numbers on the same machine, release build, several runs.
- e2e smoke that all actions and tool windows are still registered.
- Not measured yet.

## Решение

- Решение: берём с поправкой. При apply разбить на отдельные PR по пунктам.
- Приоритет: P2, сложность M суммарно
- Что поправить в proposal перед apply: пункт 12-7 из этого change вынести. Число 2050 модулей не воспроизведено: независимый упрощённый обход дал 1643 модуля, и ни одно из чисел не характеризует релизный бандл напрямую.
- Порядок и зависимости: assembly и pytest независимы. VCS делать после подтверждения мейнтейнером. Файлы: ide-host/src/ops/{assembly,pytest_fixtures,vcs}.rs, ide-host/src/project.rs при переносе состояния в Project (project.rs общий с review-editor-watcher-self-join, review-editor-save-blocks-all-edits, review-net-session-prs-debounce; конфликта по функциям не подтверждено).
- Не проверено: размер удерживаемой памяти в кэшах.

Пункты:

- 12-6, assembly: берём. Заменять запись по пути (assembly.rs:107-116,136-160 сохраняет все версии одного пути) и ограничить кэш, учесть конкурентное завершение старого запроса. Риск низкий-средний.
- 12-6, pytest: берём. Ограничить число файлов в кэше (pytest_fixtures.rs:705-723 заменяет версию, но не ограничивает количество).
- 12-6, VCS (LAST_ROWS, STATUS_FAILURES): берём с переносом состояния обеих карт в Project. Нужно подтверждение мейнтейнера.
- 12-7, холодный старт: выносим в отдельное исследование review-x-workbench-startup-measure (P2, S; каталог здесь не создан). Нужны таймлайн WebKit, границы динамического импорта в main.tsx, анализ релизного бандла и несколько холодных запусков. markStartup("script") срабатывает уже после статических зависимостей workbenchBoot.ts, разность features минус script включает настройки и активацию. Правок продуктового кода пока нет; перестройку регистрации действий и ленивую загрузку рассматривать отдельным proposal после измерений.

### Принятое решение

- Вариант: перенести LAST_ROWS и STATUS_FAILURES в Project (рекомендация Codex). Ограниченный глобальный кэш даёт устаревшие данные и требует политики вытеснения; очистка при закрытии окна рискует стереть состояние проекта, открытого в другом окне (lib.rs:604-614 показывает, что закрытие окна и конец жизни проекта различаются).
- Следствие: после повторного открытия недоступной рабочей копии старые строки исчезнут, предупреждение может повториться. STATUS_FAILURES удаляется после успешного ответа; старые строки используются при полном запросе с ошибкой, когда ответил другой backend.
- Что подтвердить мейнтейнеру: что видимое поведение повторного открытия меняется описанным образом.

## Итог

Дата: 2026-12-22. Код сверяли с upstream/main 87f5a2882, ничего не запускали.

Вердикт: не стоит делать, пункт 12-7 вынесен.

- 12-6, `TYPES` (`crates/ide-host/src/ops/assembly.rs:116-160`): старые версии сборки остаются, но запись появляется, только когда пользователь сам раскрывает сборку, и это список имён.
- 12-6, кэш pytest (`pytest_fixtures.rs:706-725`): запись по пути заменяется, размер ограничен числом тестовых файлов в открытых проектах.
- 12-6, `LAST_ROWS` и `STATUS_FAILURES` (`crates/ide-host/src/ops/vcs.rs:85-90`): по одной записи на рабочую копию SVN или Perforce. Перенос в `Project` меняет видимое поведение и требует решения мейнтейнера, а выигрыш — небольшая память.
- 12-7, холодный старт: ведём в `review-x-workbench-startup-measure`.

Память ни одного из кэшей не замеряли. Если замер покажет рост, вопрос можно открыть снова.
