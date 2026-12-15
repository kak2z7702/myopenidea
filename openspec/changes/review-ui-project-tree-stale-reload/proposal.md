# Перечитывать папку в Project view, если она изменилась во время чтения

Тип — исправление бага. Нашли при статическом ревью main, в приложении не воспроизводили.

## Проблема

`load(path, force)` в сторе Project view склеивает одновременные чтения одной папки через `inflight`. Проверка `inflight` стоит до учёта `force`, поэтому принудительная перезагрузка тоже присоединяется к уже идущему чтению и новый `readDir` не отправляет (`src/features/project-tree/store.ts:1091-1109`).

1. Пользователь (или сборка, или `git checkout`) создаёт `src/a.txt` в раскрытой папке `src/`. Бэкенд шлёт `fsChanged`.
2. `applyFsChange` (`store.ts:1216`) считает план и вызывает `reloadDirs(["src"])`, тот вызывает `load("src", true, "reload")` (`store.ts:1195-1213`). Стор кладёт запрос R1 в `inflight` и отправляет `readDir("src")`.
3. Бэкенд читает `src/` для R1: в листинге есть `a.txt`, `b.txt` ещё нет.
4. До того как ответ R1 дошёл до UI, в `src/` появляется `b.txt`. Бэкенд шлёт второй `fsChanged` для `src/`.
5. `applyFsChange` снова вызывает `load("src", true, "reload")`. `inflight.get("src")` возвращает R1, и функция отдаёт промис R1 (`store.ts:1099-1105`). Здесь расходится: принудительная перезагрузка нужна потому, что папка изменилась после прошлого чтения, а её закрывает чтение, начатое до изменения.
6. Ответ R1 приходит, стор сохраняет листинг без `b.txt`.
7. Project view показывает `src/` без `b.txt`, пока папку не тронет следующее событие или пользователь не сделает Reload from Disk.

Окно гонки — время одного `readDir` плюс ожидание в `withReadSlot` (не больше 8 чтений одновременно, `store.ts:1026`). Оно растёт как раз тогда, когда меняется много папок сразу: checkout, вывод сборки, кодогенерация.

Где именно проблема: в `load` проверка `inflight` не отличает принудительную перезагрузку от обычной загрузки.

## Что меняем

Когда `force` выставлен и для папки уже идёт чтение, помечаем запрос в `inflight` флагом «перечитать». Когда запрос завершается и поколение (`generation`) не сменилось, делаем ещё одно чтение. Все принудительные вызовы, пришедшие за это время, склеиваем в это одно повторное чтение. Промис, который получает вызывающий, должен закончиться после повторного чтения, иначе `reloadDirs` вызовет `flushPending("reload")` раньше времени.

Если R1 ещё стоит в очереди `withReadSlot` и `readDir` не отправлен, повторное чтение не нужно: R1 и так увидит новое состояние. Это стоит учесть, чтобы не удваивать чтения при массовом checkout.

Обычные (не принудительные) вызовы по-прежнему присоединяются к идущему запросу.

## Не меняется

- Лимит одновременных чтений `READ_SLOTS = 8`.
- Порядок перезагрузки в `reloadDirs`: сначала корни проектов, потом вложенные папки.
- Обработка недоступных корней и ошибок `notFound` / `invalidInput`.
- Поведение раскрытия папок и Compact Middle Packages.

## Критерий проверки

Юнит-тест в `src/features/project-tree/store.test.ts`: подменяем `projectFs().readDir`, первый вызов которого резолвится только по команде теста. Тест вызывает `applyFsChange` для `src/`, меняет подменённый листинг, вызывает второй `applyFsChange` для той же папки, отпускает первый ответ. Проверяем, что в итоговом листинге есть второй файл. Сейчас тест падает, после фикса проходит.

Дополнительно стоит проверить, что при массовом `fsChanged` на сотни папок число вызовов `readDir` выросло не больше чем на число папок, изменившихся во время чтения. Не измеряли.

## Открытые вопросы

- В приложении гонку не воспроизводили, путь подтверждён только чтением кода.
- Нужно ли повторное чтение для принудительной загрузки с `expansion` (раскрытие дерева), или только для `batch === "reload"`? Навскидку — только для reload.

## Текст для GitHub issue

Title: Project view keeps a stale folder listing when a folder changes while it is being re-read

**Summary**

`load(path, force)` in the Project view store deduplicates concurrent reads of a folder through `inflight`. The in-flight check runs before `force` is considered, so a forced reload triggered by `fsChanged` joins a `readDir` that started before the change and never re-reads the folder. The tree can then miss files until the folder changes again or the user runs Reload from Disk.

**Mechanism**

1. `src/a.txt` is created in an expanded folder. The backend emits `fsChanged`; `applyFsChange` (`src/features/project-tree/store.ts:1216`) calls `reloadDirs(["src"])`, which calls `load("src", true, "reload")` (`store.ts:1195-1213`). Request R1 is stored in `inflight` and `readDir("src")` is sent.
2. The backend lists `src/` for R1 (contains `a.txt`, not `b.txt`).
3. Before R1's reply reaches the UI, `src/b.txt` is created and a second `fsChanged` arrives.
4. `applyFsChange` calls `load("src", true, "reload")` again. `inflight.get("src")` returns R1 and the function returns R1's promise (`store.ts:1099-1105`). No new read is issued.
5. R1's listing (without `b.txt`) is stored and shown.

The window is one `readDir` round-trip plus queueing in `withReadSlot` (8 concurrent reads, `store.ts:1026`), which grows when many folders change at once (checkout, build output, codegen).

**Expected vs actual**

- Expected: after the last `fsChanged` for a folder, the Project view shows the folder's current contents.
- Actual: the folder can show a listing read before the last change.

**Proposed fix**

When `force` is set and a read is already in flight, mark the request as needing a re-run. When it settles and `generation` is unchanged, issue one more read, coalescing all forced calls that arrived meanwhile. The promise returned to callers should settle after the follow-up read so `reloadDirs` flushes the final listing. If the in-flight request is still queued in `withReadSlot` and has not called `readDir` yet, no re-run is needed. Non-forced callers keep joining the in-flight request.

**How to verify**

Unit test in `src/features/project-tree/store.test.ts`: fake `projectFs().readDir` whose first call resolves only when the test releases it; trigger `applyFsChange` for `src/`, change the fake listing, trigger a second `applyFsChange` for the same folder, release the first reply; assert the final listing contains the second file. It fails today and should pass after the fix.

Found by static code review; not reproduced in the running app. Read count under a large checkout was not measured.

## Решение

- Решение: берём с поправкой
- Приоритет: P1, сложность M
- Что поправить в proposal перед apply: учесть все принудительные чтения, включая `loadDir(path,true)` из `operations.ts`; отдельного принудительного пути expansion в просмотренном коде нет, ожидание свободного слота само по себе устаревшего снимка не создаёт. Ставить признак повторного чтения после фактического запуска `readDir`, обрабатывать и изменения, пришедшие во время повторного чтения. Общий promise должен дождаться актуального результата. Сохранить `generation`, обработку удаления папок, порядок корней, лимит слотов и семантику `pending`. Проверить совместимость с `model.ts`, `operations.ts`, `index.ts`.
- Порядок и зависимости: независимое исправление P1, можно начинать сразу. Общий файл `src/features/project-tree/store.ts`. Замеры Tree из review-ui-minor-fixes делать после этого. Совместно проверить с review-core-fs-create-file-main-thread обновление дерева после создания файла во время незавершённого чтения.
- Не проверено: воспроизведение в приложении, частота ситуации. Риск средний, особенно при непрерывном потоке событий.
