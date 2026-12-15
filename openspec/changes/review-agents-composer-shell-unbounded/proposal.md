# Команды `!` в композере агента копят весь вывод в памяти и оставляют дочерние процессы

Тип — стабильность. Нашли при статическом ревью main; ничего не собирали и не запускали.

## Проблема

1. Пользователь пишет в композере агента `!<команда>`. `shell::run` запускает `$SHELL -c <команда>` (на Windows — `cmd /D /S /C`) с `kill_on_drop(true)`, но без `ide_core::process::own_group` (`crates/ide-agent/src/shell.rs:68-72`, `92-106`). Соседние запуски в этом крейте (`native/mod.rs`, `native/claude/cli.rs`) свою группу заводят.
2. Задача `finished` читает stdout и stderr через `read_to_end` в `Vec` без ограничения размера (`shell.rs:79-84`). Только после этого `tail()` оставляет последние 32 КиБ (`MAX_STREAM`, `shell.rs:11`, `108-118`).
3. Здесь расходится первое: команда с большим или бесконечным выводом (`!cat big.log`, `!yes`, `!tail -f x`) растит память без границы, пока пользователь не нажмёт Stop. Хранить нам нужно только хвост.
4. Здесь расходится второе: `!npm run dev &` или любая команда, которая запускает фоновый процесс. Shell выходит, внук держит пайпы, `read_to_end` не заканчивается, и команда выглядит зависшей. `child.wait()` вызывается только после чтения.
5. Здесь расходится третье: по Stop (`cancel`) `Child` сбрасывается, и `kill_on_drop` убивает только сам shell (`shell.rs:85-89`). Внуки (`node`, `gradle`, dev-сервер) продолжают работать сиротами.

Где именно проблема: `shell::run` читает пайпы без ограничения размера и времени и убивает только прямой процесс, без группы.

## Что меняем

- Запускаем shell в своей группе (`own_group`) и при отмене или сбросе убиваем дерево (`kill_tree_of`), как в `native/claude/cli.rs`.
- Читаем пайпы через кольцевой буфер, который держит последние `MAX_STREAM` байт.
- После выхода shell ждём слив пайпов недолго, по образцу `OUTPUT_DRAIN` в `ide-jsonrpc`, и возвращаем то, что успели прочитать.
- Добавляем тесты рядом с существующими в `shell.rs`.

## Не меняется

- Формат `Ran`, `shown()` и `context()`, предел `MAX_STREAM`, маркер `…` у обрезанного вывода.
- Выбор shell (`$SHELL`, `/bin/sh`, `COMSPEC`) и рабочая папка.

## Критерий проверки

Тесты рядом с существующими в `shell.rs`, пока не писали и не гоняли:

- `run("yes | head -c 200000000", …)` возвращает вывод длиной не больше 32 КиБ плюс маркер, а память не растёт до 200 МБ.
- `run("sleep 30 & echo hi", …)` быстро возвращает `hi`.
- После отмены `run("sh -c 'sleep 30'")` процесса `sleep` не остаётся.

Не измеряли.

## Открытые вопросы

- Должен ли `!npm run dev &` оставлять dev-сервер работать после возврата команды? Сейчас по Stop он остаётся случайно. Склоняемся к тому, что фоновое по `&` после нормального выхода shell не трогаем, а по Stop убиваем всю группу. Нужно решение мейнтейнера, это меняет поведение по умолчанию.
- На Windows дерево процессов убивается иначе; там не проверяли.

## Текст для GitHub issue

Title: Composer `!` commands buffer all output in memory, can hang on background children, and leave orphans on Stop

### Summary

`ide-agent`'s `shell::run` reads the whole stdout/stderr into unbounded buffers before keeping the last 32 KiB, waits for EOF with no bound, and starts the shell without its own process group. Found by static review; not reproduced.

### Mechanism

1. `!<command>` runs `$SHELL -c <command>` with `kill_on_drop(true)` but without `ide_core::process::own_group` (`crates/ide-agent/src/shell.rs:68-72`, `92-106`); other launchers in the crate (`native/mod.rs`, `native/claude/cli.rs`) use it.
2. `finished` does `read_to_end` on both pipes into unbounded `Vec`s (`shell.rs:79-84`); `tail()` trims to `MAX_STREAM` (32 KiB) only afterwards (`shell.rs:11`, `108-118`).
3. Large or endless output (`!yes`, `!tail -f x`) grows memory without bound until Stop.
4. `!npm run dev &`: the shell exits, the grandchild keeps the pipes open, `read_to_end` never ends, and the command looks hung.
5. On Stop, dropping the `Child` kills only the shell (`shell.rs:85-89`); grandchildren keep running.

### Expected vs actual

- Expected: memory bounded by `MAX_STREAM`, the command returns once the shell exits, Stop ends the whole tree.
- Actual: unbounded memory, possible hang, orphaned processes.

### Proposed fix

- Start the shell in its own group and kill the tree on cancel/drop (`kill_tree_of`).
- Read through a ring buffer that keeps only the last `MAX_STREAM` bytes.
- After the shell exits, wait for the pipes only briefly (like `OUTPUT_DRAIN` in `ide-jsonrpc`).

### How to verify

Unit tests next to the existing ones (not written or run yet):

- `run("yes | head -c 200000000", …)` returns ≤ 32 KiB + marker.
- `run("sleep 30 & echo hi", …)` returns `hi` quickly.
- A cancelled `run("sh -c 'sleep 30'")` leaves no `sleep` process.

Not measured. Whether a `&` background process should survive a normal exit is a product decision (`needs-decision`).

## Решение

- Решение: ждёт мейнтейнера (принятое решение ниже)
- Приоритет: P1, сложность M
- Что поправить в proposal перед apply: при любом решении нужны ограниченный хвост каждого потока (с маркером усечения и корректными границами UTF-8), параллельное ожидание выхода shell и абсолютный дедлайн дочитывания. При явном Stop или прерывании ещё выполняющейся команды завершать всё дерево процессов.
- Порядок и зависимости: файлы `ide-agent/shell.rs`, при необходимости `ide-core/process.rs`. Параллельно с остальными, если согласован API управления процессами. С `review-agents-plugin-process-pipe-hang` общие правила дедлайна и отмены, реализации в разных файлах.
- Не проверено: поведение на Windows. Гарантировать выживание произвольного процесса с `&` нельзя: закрытие захваченных труб может остановить пишущего потомка.

### Принятое решение

- Вариант: сохранять фоновые процессы после нормального выхода shell (вариант 1 у Codex). Группу после нормального выхода не уничтожаем.
- Расхождение: в постановке группы было сказано, что процессы с `&` не должны переживать выход shell по умолчанию. Codex рекомендует обратное, следуем Codex. Причина: так сохраняется привычный смысл `&` и работают dev-серверы. Вариант "всегда завершать группу" ломает намеренный фоновый запуск, а управляемый фоновый режим требует отдельного UX.
- Мейнтейнеру подтвердить: что после возврата команды IDE больше не управляет жизненным циклом таких процессов, и что это приемлемо. Нужен label `needs-decision`.
