# Не перечитывать все изменённые файлы на каждом git status ради проверки CRLF

Тип — производительность. Находка статического ревью, severity medium. Путь кода подтверждён чтением, стоимость мы не измеряли.

## Проблема

1. IDE делает полный или частичный git status: на `vcs_status` после отложенного `vcsChanged` или после действия пользователя. В конце `status()` и scoped-варианта вызывается `drop_line_ending_only` (`crates/ide-vcs/src/status.rs:35,207`).
2. `drop_line_ending_only` (`status.rs:47-53`) зовёт `line_ending_candidates` (`status.rs:98-127`). Та берёт все строки с `unstaged == Modified`.
3. Для них `line_ending_candidates` загружает индекс ещё раз через `repo.index_or_empty()` (`status.rs:105`). Если статус шёл через gitoxide, индекс только что уже читали; если через CLI git, мы читаем его в процессе впервые, но разбор всё равно делаем на каждом обновлении.
4. Для каждой строки, у которой в индексе обычный файл, функция читает файл целиком через `std::fs::read` (`status.rs:118`) и только после этого проверяет `contains(b'\r')`.
5. Здесь расходится с комментарием «Without a candidate … no process runs»: процесс git и правда не запускается, но чтение всех изменённых файлов с диска происходит на каждом обновлении, даже когда CRLF нет ни в одном файле (обычный случай). Стоимость растёт с суммарным размером изменённых файлов. После прогона форматтера или на ветке с большим рефакторингом (тысячи изменённых файлов) каждое обновление статуса заново читает их все, плюс второй разбор индекса, который в монорепо бывает на сотни тысяч записей.

Где именно проблема: `line_ending_candidates` на каждом статусе читает каждый изменённый файл целиком, без кеша по stat.

## Что меняем

- Кешируем решение «кандидат или нет» по `(rel_path, mtime, size)` в пределах репозитория и пропускаем файлы, у которых stat не менялся с прошлой проверки.
- Если статус шёл через gitoxide, переиспользуем уже загруженный индекс, а не грузим его второй раз.
- По желанию пропускаем проверку целиком, если в репозитории нет атрибутов `eol`/`text` и не задан `core.autocrlf`. Тут надо убедиться, что так не теряем случай из #9342, см. вопросы.

В отчёте ревью предлагалось ещё читать файл кусками до первого `\r`. Для обычного файла без CR это ничего не экономит: чтобы убедиться, что CR нет, всё равно читаем файл до конца. Помогает только для файлов с CR, а их мало. Поэтому основная экономия — кеш по stat.

## Не меняется

- Какие строки остаются в Changes: результат `drop_line_ending_only` должен совпадать с нынешним. Тесты в `status.rs` (около строк 1040-1055) про CRLF продолжают проходить.
- Restricted Mode по-прежнему пропускает проверку.
- `git diff --numstat` для кандидатов запускается так же.

## Критерий проверки

- Criterion-бенч `status()` (`pnpm perf:rust`) на фикстуре с 5 000 изменённых LF-файлов примерно по 50 КБ: время и объём прочитанного до и после. Не измеряли.
- Тест: второй вызов статуса без изменений файлов не читает их содержимое (например, через счётчик в тестовой обёртке чтения).
- Существующие CRLF-тесты `status.rs` проходят без изменений.

## Открытые вопросы

- Где хранить кеш: в `Repo` или рядом со статусом? И когда его чистить (смена HEAD, изменение индекса)? Решим при реализации.
- Безопасно ли пропускать проверку без `eol`/`text`/`core.autocrlf`: файл с CRLF в рабочем дереве при LF в индексе без нормализации git покажет как изменённый и `git diff` будет непустым. Не проверяли, нужен ли тогда кандидат.
- Насколько это заметно на реальных репозиториях — не измеряли.

## Текст для GitHub issue

Title: Every git status refresh re-reads all modified files in full for the CRLF check

**Summary**

After each full or scoped status, `drop_line_ending_only` calls `line_ending_candidates`, which loads the index again and reads every worktree-modified file in full before checking for `\r`. No `git` process runs when there are no candidates, but the file reads happen on every refresh, even when no file has CRLF. The cost scales with the total size of modified files. Found by static review; not measured.

**Mechanism**

1. `status()` and the scoped status end with `drop_line_ending_only` (`crates/ide-vcs/src/status.rs:35,207`).
2. `drop_line_ending_only` (`status.rs:47-53`) calls `line_ending_candidates` (`status.rs:98-127`), which takes all rows with `unstaged == Modified`.
3. It loads the index via `repo.index_or_empty()` (`status.rs:105`), which the gitoxide status path has just read.
4. For each row whose index entry is a regular file, it reads the whole file with `std::fs::read` (`status.rs:118`) and only then checks `contains(b'\r')`.

**Expected vs actual**

- Expected: a refresh with no relevant file changes does not re-read file contents.
- Actual (by code reading): each refresh reads every modified file in full and re-parses the index. After a formatter run or on a large refactor branch this is thousands of files per refresh.

**Proposed fix**

- Cache the candidate decision per `(rel_path, mtime, size)` and skip files whose stat is unchanged since the last check.
- Reuse the index snapshot from the gitoxide status run.
- Optionally skip the check when the repo has no `eol`/`text` attributes and `core.autocrlf` is unset (needs checking against the #9342 case).

Note: reading in chunks and stopping at the first `\r` doesn't help LF-only files, which still have to be read to the end; the stat cache is the main saving.

**How to verify**

- Criterion bench of `status()` (`pnpm perf:rust`) on a fixture with 5,000 modified LF files of ~50 KB: wall time and bytes read before/after. Not measured.
- Existing CRLF tests in `status.rs` must keep passing (results unchanged).

## Решение

- Решение: берём с поправкой
- Приоритет: P1, сложность M
- Что поправить в proposal перед apply:
  - Ключ `(rel_path, mtime, size)` недостаточен: результат зависит от `entry.id`, режима и содержимого. Кешировать признак CR и нормализованный хеш, сверять с актуальным индексом, ограничить размер кеша, предусмотреть инвалидацию при изменениях и ненадёжном stat.
  - Не пропускать проверку по отсутствию `eol`/`text`/`core.autocrlf` без доказательства эквивалентности. Сохранить финальный `git diff`, обработку частично staged-файлов и сценарии `status.rs:1034–1055`.
  - Повторный разбор индекса обязательным не считать: `repo.rs:23–59` содержит кеш gitoxide. Критерий «нет повторных чтений» применять именно к CRLF-проверке.
  - Риск средний: неверный кеш даст ошибки в списке Changes.
- Порядок и зависимости: прямых пересечений нет, можно параллельно; по очереди идёт после SFTP, секретов и пробросов. Файлы: `crates/ide-vcs/src/{status,lib,repo}.rs`.
- Не проверено: реальная стоимость, доля повторных чтений, выигрыш от переиспользования индекса.
