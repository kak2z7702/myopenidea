# Проверять ревизию и писать список blame-игнора атомарно

Тип — ошибка. Находка статического ревью, severity medium. Код подтверждён чтением, на практике не воспроизводили.

## Проблема

1. Вызывается команда `vcs_ignore_blame_revision` (`crates/ide-host/src/ops/vcs/commands.rs:1356`) и дальше `Repo::ignore_blame_revision(&str)` (`crates/ide-vcs/src/lib.rs:1495`). В коде фронтенда на main вызова этой команды мы не нашли (искали по `.ts`, `.tsx`, `.rs`, `.wit` в снимке main, кроме `bindings.ts`), так что вызывать её может плагин, агент или будущий UI.
2. `write::ignore_blame_revision` (`crates/ide-vcs/src/write.rs:124-142`) передаёт строку в `append_revision` (`write.rs:112`), которая делает только `trim()`.
3. Проблемный шаг. Никто не проверяет, что это полный hex-id объекта (git в файле ignore-revs требует полные имена). Сокращённый id, имя ветки или строка с переводом строки внутри попадает в `.git-blame-ignore-revs` (или в файл из `blame.ignoreRevsFile`) как одна или несколько строк.
4. Следующий `git blame --ignore-revs-file` падает для этого репозитория с «invalid object name», и так же падает каждый запрос annotate, пока пользователь не поправит файл руками. Файл обычно закоммичен в репозиторий.
5. Файл пишется через `std::fs::write` (усечение, потом запись). Сбой или полный диск между ними оставляет пустой или частичный список. `ignore.rs` в этом же крейте заменяет свои файлы атомарно, здесь так не сделано.

Где именно проблема: ревизия не валидируется перед записью, а сам файл перезаписывается неатомарно.

## Что меняем

- Требуем, чтобы `commit` был 40 или 64 символами hex в нижнем регистре, либо разрешаем его через `git rev-parse --verify` в полный id до записи.
- Пишем файл через временный файл в том же каталоге и `persist`.
- Тест на отказ для некорректной строки и на то, что файл не меняется.

## Не меняется

- Формат файла: порядок строк, окончания строк, отсутствие дублей (`append_revision`).
- Выбор файла (`blame.ignoreRevsFile` либо `.git-blame-ignore-revs`) и запись local config.
- Публичная сигнатура `ignore_blame_revision`.

## Критерий проверки

- Тесты: сокращённый id, имя ветки и строка с `\n` возвращают ошибку и не меняют файл. Не писали.
- Существующие тесты `blame_ignore.rs`, `blame_cache.rs`, `blame_home_paths.rs` проходят.
- Атомарность записи отдельным тестом не проверить, смотрим по коду.

## Открытые вопросы

- Разрешать ли сокращённые id и ref через `rev-parse` (удобнее для вызывающего) или отвергать (строже)? Предлагаем `rev-parse`, но не проверяли, как это работает для коммитов из других репозиториев.
- Нужен ли вообще путь через IPC для плагинов и агентов, если UI его не использует? Это вопрос мейнтейнерам, мы не искали в других репо.

## Решение

- Решение: берём.
- Приоритет: P3 (оценка: в main нет UI, который к этому приводит), сложность S (оценка).
- Файлы: `crates/ide-vcs/src/write.rs`. Общих файлов с другими review-vcs change нет.

## Текст для GitHub issue

Title: "Ignore revision in blame" writes an unvalidated string, non-atomically, into `.git-blame-ignore-revs`

**Summary**

`Repo::ignore_blame_revision` appends whatever string it is given to the blame ignore-revs file, after only trimming it, and writes the file with a plain `std::fs::write`. A value that is not a full object id breaks `git blame --ignore-revs-file` for the whole repository until the file is fixed by hand. Found by static review; not reproduced. I did not find a frontend caller on `main`; the IPC command `vcs_ignore_blame_revision` is exposed.

**Mechanism**

1. `vcs_ignore_blame_revision` (`crates/ide-host/src/ops/vcs/commands.rs:1356`) calls `Repo::ignore_blame_revision` (`crates/ide-vcs/src/lib.rs:1495`).
2. `write::ignore_blame_revision` (`crates/ide-vcs/src/write.rs:124-142`) calls `append_revision` (`write.rs:112`), which only trims.
3. An abbreviated id, a ref name, or a string with an inner newline becomes one or more lines of the file.
4. `git blame --ignore-revs-file` then fails with "invalid object name", and so does every annotate request.
5. The file is written with `std::fs::write` (truncate then write); a crash or full disk leaves an empty or partial list.

**Expected vs actual**

- Expected: invalid input is rejected and the file is replaced atomically.
- Actual (by code reading): invalid input is written, and annotate stays broken until manual edit.

**Proposed fix**

Accept only 40 or 64 lowercase hex characters (or resolve with `rev-parse --verify` first). Write through a temp file in the same directory and `persist`, as `ignore.rs` does.

**How to verify**

- Unit tests: abbreviated id, branch name, and a string containing a newline are rejected and the file is unchanged. Not written yet.
- Existing blame ignore tests must pass.

## Итог

Дата: 2026-12-22. Код сверяли с upstream/main 87f5a2882, ничего не запускали.

Вердикт: не стоит делать.

Проверки формата действительно нет: `append_revision` делает только `trim()` (`crates/ide-vcs/src/write.rs:112-144`). Но утверждение, что фронтенд команду не вызывает, для нынешнего main неверно: её зовёт пункт «Ignore This Commit» в аннотациях (`src/features/vcs/blame.ts:721, 754-756`). Он передаёт `l.commit` из строки blame, то есть полный id. Других вызовов по `src`, `plugins`, `wit` и `crates` мы не нашли. Сокращённый id или имя ветки до записи не доходит, а неатомарная запись маленького файла по явному действию пользователя отдельного PR не стоит.
