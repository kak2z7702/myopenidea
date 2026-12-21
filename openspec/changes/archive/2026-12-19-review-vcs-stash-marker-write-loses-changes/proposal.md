# Откатывать stash, если не удалось записать маркер сохранённых изменений

Тип — ошибка, потеря данных (с точки зрения пользователя). Находка статического ревью, severity medium, приоритет по нашей оценке P0. Путь ошибки подтверждён чтением кода, воспроизвести не пробовали.

## Проблема

1. Пользователь переключает ветку, делает merge, rebase или pull с локальными изменениями. Эти операции зовут `preserve::save_locked` (`crates/ide-vcs/src/preserve.rs:34`).
2. `stash_local_changes` (`preserve.rs:44`) запускает `git stash push`. Рабочее дерево чистое, изменения лежат в одной записи stash.
3. Код пишет `.git/openidea-saved-deletions`. Здесь откат есть: при ошибке зовётся `restore_entry` (`preserve.rs:52-54`). Если список удалённых файлов пуст, вызывается `remove_if_exists(&deleted_list)?` (`preserve.rs:50`), и тут отката нет.
4. Дальше `write_marker(r, &saved)?` (`preserve.rs:59`): tempfile в `.git`, запись, `persist`. Отката нет.
5. Проблемный шаг. Если `write_marker` (или `remove_if_exists` из шага 3) падает (диск полон, нет прав на `.git`, антивирус держит файл), `?` сразу возвращает ошибку. Все остальные шаги функции откатываются через `rolled_back(..., restore_entry(...))`, этот нет.
6. Вызывающий видит ошибку и прерывает операцию. Файлы на диске чистые. Единственная копия работы лежит в `stash@{0}` с сообщением «Local changes saved before ...». Маркера нет, поэтому IDE не знает про сохранённые изменения и не предложит их вернуть.
7. Пользователь смотрит на пустое дерево и сообщение об ошибке. Если он не знает про stash, считает изменения потерянными. Сами объекты в git остаются, пока их не уберёт gc, но путь к ним знает только тот, кто сам откроет `git stash list`.

Где именно проблема: после успешного `git stash push` ошибка записи маркера (и ошибка удаления старого списка удалений) возвращается без `restore_entry`, хотя соседние ветки откатываются.

Условия срабатывания: нужна ошибка ввода-вывода именно при записи файла в `.git` сразу после успешного stash. Редкая, но не искусственная: полный диск, права, блокировка файла на Windows. Другие ошибки (например, `stash_local_changes` вернул «Could not identify the stash», `preserve.rs` строка с `ok_or_else(error)`) оставляют stash без маркера по тому же механизму; их мы в этот change не берём, см. вопросы.

## Что меняем

- Оборачиваем `write_marker(r, &saved)?` так же, как соседние шаги: `map_err(|e| rolled_back(e, restore_entry(r, saved, false)))`. Пока `saved` перемещён в `restore_entry`, перестраиваем код так, чтобы значение было доступно (клон `Stash` или порядок использования).
- То же для `remove_if_exists(&deleted_list)?`.
- Тест: подмена записи маркера на падающую (или `.git` только для чтения после шага stash) и проверка, что после ошибки изменения вернулись в рабочее дерево и stash не осиротел.

## Не меняется

- Формат маркера и список удалённых файлов.
- Поведение при успешной записи маркера и ветки с автоматической полкой (`capture_stash`).
- Логика `restore_entry`.

## Критерий проверки

- Тест на ошибку `write_marker` после `stash_local_changes`: до фикса рабочее дерево чистое и stash остаётся, после фикса изменения в дереве и нет лишней записи stash. Не писали, не запускали.
- Существующие тесты `preserve.rs` и интеграционные тесты checkout/merge с локальными изменениями проходят.

## Открытые вопросы

- Как в тесте надёжно сделать падение записи в `.git` на всех платформах (read-only каталог не действует под root и на Windows работает иначе)? Возможно, нужен инъектируемый writer. Не проверяли.
- Брать ли сюда же случай «stash создан, но не опознан» (`Could not identify the stash ...`)? Там откатывать нечего по записи, но можно показать пользователю, где лежит stash. Предлагаем отдельным вопросом, не расширяя объём.
- Что делает `restore_entry`, если сам падает (конфликт при применении)? Ошибка отката попадёт в сообщение через `rolled_back`, но stash при этом останется. Не проверяли, нужно ли в этом случае тоже писать маркер.

## Решение

- Решение: берём.
- Приоритет: P0 (оценка: теоретическая потеря работы пользователя, хотя данные остаются в stash). Сложность: S (оценка).
- Файлы: `crates/ide-vcs/src/preserve.rs`. С другими review-vcs change общих файлов нет.

## Текст для GitHub issue

Title: Failed marker write after `git stash push` leaves local changes only in the stash, with no rollback

**Summary**

`preserve::save_locked` stashes local changes before checkout/merge/rebase/pull. Every step after the stash rolls back via `restore_entry` on failure except writing the marker file (and removing the stale deletions list). If that write fails, the operation aborts with an error, the working tree is clean, and the only copy of the user's work is `stash@{0}`; the IDE has no marker and never offers to restore it. Found by static review; not reproduced.

**Mechanism**

1. A checkout/merge/rebase/pull with local changes calls `save_locked` (`crates/ide-vcs/src/preserve.rs:34`).
2. `stash_local_changes` runs `git stash push` (`preserve.rs:44`); the working tree becomes clean.
3. `.git/openidea-saved-deletions` is written; failure here rolls back (`preserve.rs:52-54`). When the list is empty, `remove_if_exists(&deleted_list)?` (`preserve.rs:50`) has no rollback.
4. `write_marker(r, &saved)?` (`preserve.rs:59`) has no rollback either. On I/O error (full disk, permissions on `.git`, locked file) the `?` returns immediately.
5. Later steps (`capture_stash`, second `write_marker`, `stash_drop`) all call `rolled_back(..., restore_entry(...))`.

**Expected vs actual**

- Expected: on any failure after the stash, the changes are restored to the working tree and the user sees the error.
- Actual (by code reading): the error is reported, the tree is clean, the changes exist only in the stash entry "Local changes saved before ...", and nothing in the IDE points to it.

**Proposed fix**

Wrap both calls like the neighbouring steps: `map_err(|e| rolled_back(e, restore_entry(r, saved, false)))`, adjusting ownership of `saved`. Add a unit test that makes the marker write fail after the stash step.

**How to verify**

- Unit test with an injected failing marker write (or read-only `.git` after the stash step); assert the changes are back in the working tree. Not written or run yet.
- Existing `preserve` and checkout/merge integration tests must still pass.
- Not reproduced: the trigger (disk full, permissions) was not exercised.
