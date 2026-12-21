# Дать мутирующим git-командам отмену, таймаут и лимит вывода

Тип — стабильность. Находка статического ревью, severity medium. Код подтверждён чтением; зависание зависит от хука или credential helper, воспроизвести не пробовали.

## Проблема

1. Пользователь нажимает Commit (или Add, Restore, Reset, Switch, Merge, Stash, Apply). Эти операции, CLI-вариант status, `blame --contents` и многие чтения идут через `run`, `run_raw`, `run_env`, `run_paths`, а они все через `run_raw_env_once` (`crates/ide-vcs/src/cli.rs:490-535`).
2. `run_raw_env_once` запускает git и блокируется в `child.wait_with_output()` (`cli.rs:518`). Нет `CancellationToken`, нет таймаута, stdout и stderr собираются без ограничения по размеру.
3. Git здесь запускает хуки репозитория (`pre-commit`, `post-checkout`, `post-merge`, `reference-transaction`); `core.hooksPath` обнуляется только в Restricted Mode. Хук, фильтр или credential helper, который завис (ждёт сеть, блокировку, окно), блокирует поток команды Tauri.
4. Проблемный шаг. Пользователь не может отменить: токена нет. Единственный выход — убить IDE, и git-процесс остаётся сиротой: в этой ветке нет `own_group`/`terminate_tree` (они есть только в `run_capture`, `cli.rs:788` и `cli.rs:1105`).
5. Большой `git diff` или `git log` через `run` целиком лежит в памяти, а потом ещё раз как lossy String.
6. Для отменяемых вызовов уже есть `run_capture` (`cli.rs:733`) с токеном, лимитом и группой процессов. Мутирующие вызовы им не пользуются.

Где именно проблема: путь `run_raw_env_once` не отменяется, не ограничен по времени и размеру вывода и не убивает дерево процессов.

## Что меняем

- Прогоняем `run_raw_env_once` через `run_capture` с токеном, который вызывающий может передать (по умолчанию длинный таймаут), и лимитом вывода.
- Цикл повторов при `index.lock` оставляем сверху без изменений.
- Для операций, у которых есть отмена в UI, пробрасываем токен; для остальных хватает таймаута.

## Не меняется

- Список команд, которые повторяются при `index.lock`, и условия повтора.
- Коды выхода и тексты ошибок git.
- Интерактивные операции с credential helper: их поведение нужно сохранить; см. вопросы.

## Критерий проверки

- Тест с фейковым git (скрипт, который спит) для `run`: отмена токеном завершает вызов и убивает процесс-потомка. Не писали.
- Ручная проверка: хук `pre-commit` со сном на 10 минут, нажать Commit, отменить. Не запускали.
- Все тесты `cli.rs` и интеграционные тесты ide-vcs проходят.

## Открытые вопросы

- Какой таймаут по умолчанию разумен для commit с тяжёлым хуком (lint, тесты)? Решаем вместе с мейнтейнерами, мы цифры не мерили.
- Нужен ли лимит вывода для всех команд или только для чтений (diff, log)? Не проверяли, не обрежем ли мы легитимный большой вывод.
- Как это соотносится с `Credentials`-режимами `run_capture`? Для обычных вызовов нужен режим без промптов или интерактивный, не проверяли, какой совпадает с нынешним.
- Не пересекается ли это с review-net-* change про зависшие процессы. Мы их не сверяли по содержанию.

## Решение

- Решение: берём с поправкой: идём поэтапно, сначала `own_group`/`terminate_tree` и таймаут, потом токены в конкретные команды.
- Приоритет: P2, сложность L (оценка: затрагивает все вызовы git).
- Файлы: `crates/ide-vcs/src/cli.rs`; токены дойдут до `write.rs` и команд в `ide-host`. Общих файлов с другими review-vcs change нет.

## Текст для GitHub issue

Title: Mutating git commands (commit, add, reset, switch, merge, stash, ...) cannot be cancelled and have no timeout or output cap

**Summary**

Most git calls in `ide-vcs` go through `run_raw_env_once`, which blocks in `wait_with_output()` with no cancellation token, no timeout, no process group and no output cap. A stalled hook or credential helper blocks the command thread until the IDE is killed, which then orphans the git process. Found by static review; hang not reproduced.

**Mechanism**

1. `commit`, `add`, `restore`, `reset`, `switch`, `merge`, `stash`, `apply`, the CLI status fallback and many reads call `run`/`run_raw`/`run_env`/`run_paths`, which end in `run_raw_env_once` (`crates/ide-vcs/src/cli.rs:490-535`).
2. It spawns git and calls `child.wait_with_output()` (`cli.rs:518`).
3. Repository hooks run (`core.hooksPath` is blanked only in Restricted Mode). A hook that never returns blocks the thread.
4. `own_group`/`terminate_tree` are used only in `run_capture` (`cli.rs:788`, `cli.rs:1105`), so killing the IDE leaves git running.
5. Large `diff`/`log` output is held fully in memory.

**Expected vs actual**

- Expected: a long-running git call can be cancelled or times out, and the process tree is terminated.
- Actual (by code reading): no way to stop it short of killing the IDE.

**Proposed fix**

Route `run_raw_env_once` through `run_capture` with an optional caller token and a long default timeout, plus an output cap. Keep the `index.lock` retry loop on top.

**How to verify**

- Test with a fake git script that sleeps: cancellation ends the call and the child process. Not written.
- Manual: `pre-commit` hook sleeping 10 minutes, press Commit, try to cancel. Not run.
