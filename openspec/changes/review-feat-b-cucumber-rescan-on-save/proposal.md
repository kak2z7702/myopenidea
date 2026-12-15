# Не пересканировать все Cucumber-источники при сохранении любого скрипта

Тип — производительность. Нашли при статическом ревью `main`. Путь в коде подтверждён, стоимость на реальном проекте не измеряли.

## Проблема

1. У пользователя открыт файл `.feature`. Его расширение `undefinedStepCheck` добавило свою перепроверку в `recheckers` (`src/features/cucumber/index.ts:140-145`).
2. Пользователь сохраняет `src/app.ts`, или генератор либо `tsc --watch` переписывает любой `.js`, `.ts`, `.py`, `.java` или `.kt` вне исключённых папок. Приходит событие `fsChanged`.
3. Здесь расходится: обработчик `fsChanged` проверяет путь через `isCucumberSource` (`src/features/cucumber/index.ts:191-194`), а она пропускает любой файл со скриптовым расширением (`src/features/cucumber/stepIndex.ts:37-39`), есть в нём шаги или нет. Поэтому вызывается `clearStepIndex()`, и каждый открытый feature-редактор через 300 мс запускает `check()`.
4. `check()` вызывает `undefinedSteps()` (`stepIndex.ts:105-109`), та — `stepIndex()`, та — `commands.cucumberSources()` (`stepIndex.ts:47-66`). Бэкенд обходит все корни проекта, делает `stat` и читает каждый скриптовый файл до 2 МиБ, ищет в нём `Given(` и похожие вызовы и отдаёт по IPC в JSON все feature-файлы и файлы с шагами, до 4096 файлов и 64 МиБ текста (`crates/ide-host/src/ops/bdd.rs:52-95`).
5. UI заново разбирает все feature-файлы и все файлы с шагами (`featureSteps`, `stepDefinitions`). В большом TypeScript- или Python-репо полный обход и разбор повторяется на каждое сохранение, а пачка файлов от генератора запускает его на каждую пачку.

Где именно проблема: индекс сбрасывается целиком на изменение любого скрипта, хотя большинство скриптов шагов не содержат.

## Что меняем

- Инвалидируем индекс по файлам: на `fsChanged` перечитываем только изменённые пути и обновляем для них `definitions` и `steps`. Путь, в котором больше нет вызова шага, выпадает из индекса.
- Минимум: игнорируем изменения путей, которых нет в индексе и которые не `.feature`, если в их новом тексте нет вызова шага. Эту проверку можно сделать на бэкенде командой вида `cucumber_sources_for(paths)`.

## Не меняется

- Результат: те же неопределённые шаги, навигация от шага к определению и обратно.
- Лимиты `MAX_FILES`, `MAX_BYTES`, `MAX_FILE_BYTES` и исключения (`node_modules`, `site-packages`).

## Критерий проверки

- Vitest: мокаем `cucumberSources`, монтируем feature-редактор, шлём `fsChanged` по несвязанному `.ts`. Сейчас `cucumberSources` вызывается повторно, после фикса — нет.
- Тест: изменение файла с шагами по-прежнему обновляет диагностику неопределённых шагов.
- Замер `sources_in` бенчмарком `pnpm perf:rust` на большом фикстуре — не измеряли.

## Открытые вопросы

- Делаем ли новую бэкенд-команду для точечного чтения или хватит фильтра на фронте по уже прочитанному тексту? Новая команда меняет IPC и требует `pnpm gen:bindings`.

## Текст для GitHub issue

Title: Cucumber: saving any JS/TS/Java/Kotlin/Python file rescans every step source while a .feature editor is open

**Summary**

The Cucumber step index is dropped on any change to a file with a script extension, whether or not it defines steps. Each open `.feature` editor then re-runs the full backend scan (walk all roots, read every script file) and re-parses every feature and step file. Found by static review of `main`; the code path is confirmed, cost on a real project was not measured.

**Mechanism**

1. A `.feature` file is open; `undefinedStepCheck` registers a recheck in `recheckers` (`src/features/cucumber/index.ts:140-145`).
2. The user saves an unrelated `.ts`/`.js`/`.py`/`.java`/`.kt` file (or a generator rewrites many); `fsChanged` fires.
3. `isCucumberSource` matches any script extension (`src/features/cucumber/stepIndex.ts:37-39`), so the handler (`src/features/cucumber/index.ts:191-194`) calls `clearStepIndex()` and every open feature editor schedules `check()` after 300 ms.
4. `check()` calls `undefinedSteps()`, which calls `stepIndex()`, which calls `commands.cucumberSources()` (`stepIndex.ts:47-66, 105-109`). The backend walks every content root, stats and reads every script file up to 2 MiB, and returns up to 4096 files / 64 MiB over IPC (`crates/ide-host/src/ops/bdd.rs:52-95`).
5. The UI re-parses everything. In a large repo this repeats on every save or generator burst.

**Expected vs actual**

- Expected: a change to a file with no step definitions does not trigger a full rescan.
- Actual: any script change rescans and re-parses all Cucumber sources.

**Proposed fix**

- Invalidate per file: on `fsChanged`, re-read only the changed paths and update their `definitions`/`steps`.
- At minimum, ignore paths that are neither in the index nor `.feature` files unless their new text contains a step call (possibly via a backend `cucumber_sources_for(paths)` command).

**How to verify**

- Vitest: mock `cucumberSources`, mount a feature editor, emit `fsChanged` for an unrelated `.ts` file; today `cucumberSources` is called again, after the fix it should not be.
- Timing: a `pnpm perf:rust` bench of `sources_in` on a large fixture. Not measured.

## Решение

- Решение: берём с поправкой
- Приоритет: P1, сложность M
- Что поправить в proposal перед apply: начать с точечной проверки изменённых скриптов на бэкенде, полное сканирование сохранить для случаев, когда шаги могли измениться. Учесть создание первого определения, удаление, переименование, исключения, смену проекта. Полный инкрементальный индекс сложнее из-за порядка результатов и лимитов (4096 файлов, 64 МиБ на каждый корень), на первом шаге не делаем. Сохранить `trusted`, `spawn_blocking`, перегенерировать `src/bindings.ts` и обновить `src-tauri/tests/commands.snap`.
- Порядок и зависимости: независимо, можно параллельно с остальными. Общий файл `src/bindings.ts` конфликтует по генерации с review-run-minor-fixes и review-data-notebook-edit-full-snapshot (если там меняется IPC): регенерировать после слияния соседей.
- Не проверено: частота событий при сохранении из IDE, длительность обхода и разбора на больших проектах.
