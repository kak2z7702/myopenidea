# Поток file watcher может уронить последний `Arc<Watcher>` и присоединиться сам к себе

Тип — стабильность. Находка статического ревью снимка `main` (02-1), severity medium. Путь в коде мы прошли по исходникам, гонку не воспроизводили.

## Проблема

Колбэк `on_change` проекта выполняется на потоке debounce самого watcher'а (`openidea-fs-watch`, `crates/ide-vfs/src/watch.rs:253`). Внутри колбэка мы временно поднимаем `Weak<Watcher>` до сильной ссылки.

1. Поток `openidea-fs-watch`: приходит пачка событий, `DirState::run` вызывает `emit(&batch)` (`crates/ide-vfs/src/watch.rs:620`), то есть колбэк проекта.
2. Тот же поток: пока уведомление о лимите watch'ей не показано, на каждой пачке колбэк делает `watcher_weak.get().and_then(Weak::upgrade)` (`crates/ide-host/src/project.rs:1065-1066`) и получает временный `Arc<Watcher>`. Счётчик сильных ссылок равен 2.
3. Другой поток: пользователь закрывает окно проекта, `Project` с полем `watcher: Arc<Watcher>` (`crates/ide-host/src/project.rs:149`) освобождается. Счётчик падает до 1.
4. Поток `openidea-fs-watch`: временный `Arc` выходит из области видимости в конце выражения, счётчик становится 0, и `Watcher` освобождается прямо на потоке debounce.
5. `Drop for Inner` (`crates/ide-vfs/src/watch.rs:261-275`) ставит `stop`, роняет notify-watcher и вызывает `self.thread.take().join()` для хэндла текущего потока. Здесь расходится: поток ждёт завершения самого себя.
   - На Linux и macOS `pthread_join` возвращает `EDEADLK`, а std проверяет код возврата через assert и паникует («failed to join thread: Resource deadlock avoided»). Паника случается внутри `Drop` на потоке watcher'а. `let _ = t.join()` её не ловит, потому что это не `Err`, а assert внутри std.
   - На Windows std ждёт свой же хэндл через `WaitForSingleObject(INFINITE)` и не возвращается. Поток зависает навсегда и держит замыкание `emit`, а оно держит `Arc` на индекс, документы, менеджер LSP, историю и прочее. Закрытый проект не освобождается.

То же окно есть в ветке пересчёта корней (`crates/ide-host/src/project.rs:982-984`): там сильная ссылка живёт, пока работает `set_excludes`, а он в режиме PerDirectory проходит по всем наблюдаемым каталогам и снимает watch'и (`crates/ide-vfs/src/watch.rs:144-154`).

Поведение std на `EDEADLK` и на Windows мы знаем по исходникам std, на живой системе не проверяли.

Где именно проблема: `Drop for Inner` безусловно делает `join` своего потока, а колбэк на этом потоке может оказаться последним владельцем `Watcher`.

## Что меняем

- В `Drop for Inner` не делаем `join`, если код выполняется на самом потоке debounce: сравниваем `std::thread::current().id()` с `handle.thread().id()`. Флаг `stop` уже выставлен, `run` выйдет после текущей пачки.
- В колбэке проекта перестаём поднимать `Weak<Watcher>` до `Arc<Watcher>`. Для `unwatched_reason` и `set_excludes` отдаём колбэку отдельный клонируемый хэндл, который не владеет watcher'ом. По образцу `WatchScope`, который уже так делает для `covers_file`.

## Не меняется

- Контракт `Watcher`: «после возврата из `drop` колбэк не вызывается» сохраняется для обычного случая, когда `Watcher` освобождают с чужого потока.
- Логика колбэка проекта: пересчёт корней, уведомление о лимите watch'ей, исключения.
- Публичный API `ide-vfs`, кроме нового хэндла.

## Критерий проверки

- Юнит-тест в `ide-vfs`: запускаем `Watcher`, колбэк которого держит `Weak<Watcher>` и поднимает его. Через барьер внутри колбэка дожидаемся, пока колбэк держит сильную ссылку, роняем владельца с потока теста. Проверяем, что паники нет и поток колбэка завершился. Тест падает до фикса на Linux/macOS и проходит после. Пока не писали и не запускали.
- `cargo nextest run -p ide-vfs` и `-p ide-host` зелёные.

## Открытые вопросы

- Гонку мы не воспроизводили, частота в реальной работе неизвестна.
- Хватит ли только первой правки (без нового хэндла)? Без второй правки `Watcher` всё равно может освободиться на своём потоке. Без `join` это безопасно, но тогда гарантия «после drop колбэков нет» на этом пути формально не выполняется. Мы предлагаем сделать обе.
- На Windows зависание не проверяли.

## Текст для GitHub issue

Title: File watcher thread can drop the last `Arc<Watcher>` and join itself (panic on Unix, hang and project leak on Windows)

### Summary

The project's `on_change` callback runs on the watcher's own debounce thread and temporarily upgrades a `Weak<Watcher>` to an `Arc<Watcher>`. If the project is closed at that moment, the temporary `Arc` is the last strong reference, so `Watcher` is dropped on the debounce thread, and `Drop for Inner` joins the current thread. Found by code review; the race was not reproduced.

### Mechanism

1. Debounce thread (`openidea-fs-watch`, `crates/ide-vfs/src/watch.rs:253`): `DirState::run` calls `emit(&batch)` (`crates/ide-vfs/src/watch.rs:620`), which runs the project callback.
2. Same thread: until the watch-limit notice has been shown, every batch does `watcher_weak.get().and_then(Weak::upgrade)` (`crates/ide-host/src/project.rs:1065-1066`). Strong count is now 2.
3. Another thread: the project window closes and `Project` (field `watcher: Arc<Watcher>`, `crates/ide-host/src/project.rs:149`) is dropped. Strong count is 1.
4. Debounce thread: the temporary `Arc` goes out of scope; strong count reaches 0 and `Watcher` is dropped on the debounce thread.
5. `Drop for Inner` (`crates/ide-vfs/src/watch.rs:261-275`) sets `stop`, drops the notify watcher and calls `join()` on the current thread's own handle.
   - Linux/macOS: `pthread_join` returns `EDEADLK`; std asserts on it and panics inside `Drop` (`let _ = t.join()` does not catch this, it is an assert, not an `Err`).
   - Windows: std waits on its own handle with `INFINITE` and never returns. The thread hangs and keeps the `emit` closure alive, which owns `Arc`s to the project's index, documents, LSP manager, history, etc., so the closed project is never freed.

The same window exists at `crates/ide-host/src/project.rs:982-984`, where the strong reference lives while `set_excludes` walks the watched directories.

The std behaviour on `EDEADLK` and on Windows is taken from std sources; not verified on a running system.

### Expected vs actual

- Expected: closing a project while a watcher batch is being processed stops the watcher cleanly.
- Actual (by code reading): a panic in `Drop` on the watcher thread (Unix) or a permanently hung thread and a leaked project (Windows).

### Proposed fix

- In `Drop for Inner`, skip `join()` when `std::thread::current().id() == handle.thread().id()`; the `stop` flag already makes `run` return after the current batch.
- Stop upgrading to `Arc<Watcher>` in the project callback. Give the callback a cloneable handle that does not own the watcher (for `unwatched_reason` and `set_excludes`), like `WatchScope` already does for `covers_file`.

### How to verify

Unit test in `ide-vfs`: start a `Watcher` whose `on_change` upgrades a `Weak<Watcher>`; use a barrier so the test drops the owner while the callback holds the upgraded reference; assert no panic and that the callback thread exits. Should fail before the fix on Linux/macOS. Not written or run yet; Windows behaviour not tested.

## Решение

- Решение: берём с поправкой
- Приоритет: P2, сложность S
- Что поправить в proposal перед apply: сначала защита по идентификатору потока и детерминированный тест с барьером. Отдельный невладеющий handle оставить вторым этапом, если понадобится.
- Порядок и зависимости: параллельно с остальными. Файлы: ide-vfs/src/watch.rs, опционально ide-host/src/project.rs (общий с другими change'ами, но при минимальной защите Inner::drop конфликта нет; review-net-session-prs-debounce трогает ту же область событий).
- Не проверено: поведение стандартной библиотеки при join из собственного потока на Unix и Windows.
