# ide-vcs: мелкие исправления по ревью

Находки статического ревью `crates/ide-vcs`, severity low. Каждый пункт можно брать отдельным PR. Ничего из этого мы не запускали и не измеряли; везде, где написано «подтверждено», имеем в виду, что путь кода прочитан.

## Проблема

Пункты ниже независимы. У каждого своя цепочка шагов, свой мини-блок для issue и своя оценка.

### 2. Фиксированное имя временного индекса при частичном коммите (13v-7)

1. `commit_selected` (`write.rs:1000`) всегда берёт `<git_dir>/openidea-partial-index`.
2. Остальные временные индексы в крейте (`cli::TempIndex`, `pending_changes`) имеют pid и счётчик в имени.
3. Проблемный шаг. Два коммита одновременно на одном git-каталоге (второе окно IDE на том же проекте, окно Commit и действие плагина или агента) делят файл: `File::create` усекает индекс другого коммита, а `Drop` (`write.rs:~974`) первого завершившегося удаляет файл у второго.
4. Результат по чтению кода: ошибка коммита или коммит с неверным деревом.

Где именно проблема: общее имя временного файла у параллельных коммитов. Подтверждено не полностью: предположение, что второй коммит возможен одновременно, не проверяли.

### 4. Shelve откатывает файлы до того, как полка надёжно сохранена (13v-9)

1. `shelve` (`shelf.rs:~592-600`) сохраняет patch через `NamedTempFile::persist` без `sync_all` и сразу делает `revert_files` (`git restore --source=HEAD --worktree` и удаление новых файлов).
2. Проблемный шаг. При потере питания или падении ядра вскоре после этого файловая система может сохранить откат и потерять patch с отложенным выделением блоков: останется пустой или отсутствующий patch для изменений, которых уже нигде нет.
3. Также `shelve` не проверяет, что сохранённый patch применяется обратно (`git apply --check`), прежде чем удалить работу пользователя.

Где именно проблема: порядок «сохранили без fsync, сразу откатили». Статус: предположение, не воспроизводилось.

### 6. Apply полки с `--3way` сбрасывает индекс чисто применённых файлов к HEAD (13v-11)

1. Обычный apply не проходит `--check`, код запускает `git apply --3way`, он стейджит применённое.
2. Чтобы «оставить индекс как был», `apply_patch` (`patch.rs:663-667`) делает `git reset -q -- <все неконфликтные пути>`.
3. Проблемный шаг. Для пути, который пользователь раньше застейджил (целиком или частично), «как был» — это не HEAD: reset стирает прежнее staged-состояние, а новый файл из staged add превращается в неотслеживаемый. Содержимое на диске остаётся, теряется выбор staged.

Где именно проблема: `reset` к HEAD вместо восстановления индекса, каким он был до apply. Статус: поведение, возможно, задумано, но побочный эффект нигде не описан; не воспроизводили.

## Что меняем

- Пункт 2: берём `cli::TempIndex::new(r)` вместо фиксированного имени; локальный `TempIndex` в `write.rs` можно удалить.
- Пункт 4: `sync_all` на временном файле до `persist`. Проверку `apply --check` не добавляем: patch построен из того же рабочего дерева.
- Пункт 6: запоминаем индекс (`write-tree` до apply) и восстанавливаем из него записи чистых путей вместо reset к HEAD.

## Не меняется

- Список полок и формат записи полки (`INFO`, `PATCH`).
- Состав и поведение commit/apply/status при обычных именах и обычном индексе.
- Публичные сигнатуры крейта.

## Критерий проверки

- Пункт 2: два параллельных `commit_selected` на одном репозитории не мешают друг другу. Пункт 6: застейдженный файл остаётся застейдженным после unshelve. Тесты не писали и не запускали.
- Пункт 4 проверяется только чтением кода: потерю питания тестом не воспроизвести.
- Весь `cargo test -p ide-vcs` после изменения сигнатур.

## Открытые вопросы

- Пункт 2: действительно ли два коммита могут идти параллельно на одном `git_dir`? Блокировки на уровне `Repo` в `commit_selected` нет; в одном окне второй коммит, судя по `activeCommit` в `changeOps.tsx`, не начнётся, остаются два окна на одном репозитории. Не воспроизводили.
- Пункт 6: задуман ли сброс индекса? Спросить мейнтейнеров полок.
- Брать ли все пункты одним PR? По правилам проекта «одна проблема на PR», поэтому нарезаем на отдельные.

## Снято при сверке 2026-12-22

Код сверяли с upstream/main 87f5a2882, ничего не запускали. Номера оставшихся пунктов прежние.

- Пункт 1 (Compare читает файл до проверки размера): не стоит делать. Ветка срабатывает только для файла, который удалён относительно ревизии и вернулся неотслеживаемым (`compare.rs`, `reappeared`), а содержимое там нужно и для сравнения «изменился или нет».
- Пункт 3 (импорт patch в полку): не стоит делать. Импорт запускает пользователь вручную, для гонки нужны два импорта с одним именем в одно мгновение, для обрезанной записи — сбой между двумя соседними `write`.
- Пункт 5 (gutter и diff-text без лимитов): не стоит делать. Файлы больше 50 МиБ открываются только на чтение (`ide-vfs/src/encoding.rs:14`), а соседний staging-путь берёт тот же порог (`commands.rs:868`). Файл на 30 МБ из описания такой лимит не отсёк бы.
- Пункт 7 (отпечаток индекса из длины и mtime): не стоит делать. Нужны грубое разрешение mtime, индекс той же длины и запись в том же тике. Проверка перед записью уже есть (`status.rs:1060-1083`).
- Пункт 8 (имена не в UTF-8): не стоит делать отдельно. Ветка gix тоже переводит имя в строку (`status.rs:989`), и `FileStatus.rel_path` — `String`, так что правка одного CLI-пути ничего не даёт.

## Решение

- Решение: берём, режем на отдельные PR по пунктам.
- Приоритеты и сложность (наша оценка, не измерение):
  - 2: P3, S. 4: P3, S (только `sync_all`). 6: P3, M.
- Файлы: пункт 2 — `write.rs`, пункт 4 — `shelf.rs`, пункт 6 — `patch.rs`. Общих файлов у пунктов нет.

## Текст для GitHub issue

Ниже мини-блоки, по одному на пункт. Каждый можно заводить отдельным issue.

### 2. Title: Partial commit uses a fixed temporary index name

**Summary**: `commit_selected` (`crates/ide-vcs/src/write.rs:1000`) always uses `<git_dir>/openidea-partial-index`, unlike the other temp indexes in the crate. Suspected; not reproduced.

**Mechanism**: 1. Two commits on one git dir run at once. 2. `File::create` truncates the other commit's index while git reads it. 3. The first to finish deletes the file in `Drop` (`write.rs:~974`).

**Expected vs actual**: expected, independent temp files; actual, a failed commit or one with a wrong tree (by code reading).

**Proposed fix**: use `cli::TempIndex::new(r)`; drop the local type.

**How to verify**: concurrent `commit_selected` test. Not written. Whether two commits can overlap at all was not checked.

### 4. Title: Shelve reverts working files before the shelf entry is durable

**Summary**: `shelve` (`crates/ide-vcs/src/shelf.rs:~592-600`) persists the patch without `sync_all` and immediately runs `revert_files`. Suspected; not reproduced.

**Mechanism**: 1. Patch written via `NamedTempFile::persist`, no fsync. 2. `revert_files` restores HEAD and deletes new files. 3. A power loss may keep the revert and lose the patch. 4. The saved patch is never checked with `git apply --check`.

**Expected vs actual**: expected, the patch is durable and known to apply before the revert; actual, neither is guaranteed.

**Proposed fix**: `sync_all` before `persist`; `apply --check` on a temp index before `revert_files`.

**How to verify**: by code reading only; power loss was not simulated.

### 6. Title: Applying a shelf with `--3way` resets the index of cleanly applied files to HEAD

**Summary**: after `git apply --3way`, `apply_patch` (`crates/ide-vcs/src/patch.rs:663-667`) runs `git reset -q -- <clean paths>`, which drops earlier staged state of those paths. Suspected; may be intended, the side effect is undocumented.

**Mechanism**: 1. Plain apply fails `--check`. 2. `--3way` stages what it applied. 3. `reset` to HEAD removes the user's earlier staging for those paths; a staged new file becomes untracked.

**Expected vs actual**: expected, the index as before unshelving; actual, HEAD for the clean paths.

**Proposed fix**: record the index (`write-tree`) before and restore those entries.

**How to verify**: stage a file, unshelve a patch touching it via the 3-way path, compare the index. Not run.

## Итог

Дата: 2026-12-24. Код читали на upstream/main 0fa5739f7, ничего не собирали и не запускали.

Вердикт: пункт 4 вынесен в `review-vcs-shelve-fsync`, остальное не делаем.

Причина: пункты 2 и 6 содержимое файлов не теряют.

Что осталось реальным, но не стоит PR:

- Пункт 2: у частичного коммита постоянное имя временного индекса. Два коммита в одном репозитории из двух окон могут помешать друг другу, но рабочие файлы не меняются, а коммит можно исправить.
- Пункт 6: Unshelve через `--3way` сбрасывает staged у затронутых файлов. Текст цел: если версия в индексе отличается от файла на диске, git такой patch не применит (вывод из описания `--3way`, не запускали).
