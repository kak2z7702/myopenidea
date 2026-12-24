# Мелкие исправления в ide-lsp и ide-jsonrpc по итогам ревью

Тип — пакет мелких исправлений (производительность и стабильность). Нашли при статическом ревью main. Ничего не собирали, не запускали и не измеряли. Каждый пункт — отдельная issue и отдельный PR.

## Проблема

1. `DocText::apply` пересканирует остаток документа после каждой правки.
   1. `sync_change` применяет каждую правку к копии менеджера через `DocText::apply` (`crates/ide-lsp/src/lib.rs:2180`), под замком `docs`.
   2. `apply` (`crates/ide-lsp/src/text.rs:95-104`) делает `String::replace_range` (сдвигает хвост) и затем `reindex_from(start.line + 1)` (`text.rs:58-74`): обрезает индекс строк и сканирует каждый байт от правленой строки до конца документа.
   3. Сканирует самописный `memchr` на `iter().position` (`text.rs:185-187`), а не SIMD-версия из крейта `memchr`.
   4. Здесь расходится: правка в начале большого файла стоит O(размер файла) на каждое изменение, под глобальным замком. Бенч `lsp/did_change_incremental_1mb` правит строку 0 файла на 1 МБ и эту стоимость меряет, но он `OBSERVE_ONLY` (`perf/lib/rust.ts:60`) и бюджета не имеет.

   Где именно проблема: полный пересчёт начал строк вместо сдвига на дельту.

2. Учёт временно открытых файлов ломается, если поиски перекрываются с перезапуском сервера.
   1. Поиск A держит файл `F` как временную копию на поколении 1: запись `{holders: 1, generation: 1}`.
   2. Сервер перезапускается (падение или смена настроек), пока A ждёт второй запрос.
   3. Поиск B на поколении 2 вызывает `hold_transient(F, 2)` (`crates/ide-lsp/src/server.rs:973-990`). Поколения разные, поэтому запись перезаписывается на `{holders: 1, generation: 2}`, и B шлёт `didOpen` новому экземпляру.
   4. A заканчивается, `TransientFiles::drop` (`crates/ide-lsp/src/scope.rs:593-606`) вызывает `release_transient(F, 1)` (`server.rs:998-1016`). Здесь расходится: функция уменьшает счётчик записи B. `holders` становится 0, `close = generation(2) == 1` ложно, и запись удаляется.
   5. B заканчивается и вызывает `release_transient(F, 2)`. Записи нет, функция возвращает false, и B не шлёт `didClose`. `F` остаётся открытым на сервере без владельца.
   6. Раз записи нет, `suppresses_diagnostics(F)` ложно, и диагностика сервера по `F` (файл, который пользователь не открывал) попадает в Problems до следующего перезапуска.

   Где именно проблема: `release_transient` не сравнивает поколение вызывающего с поколением записи перед уменьшением счётчика.

3. Объединение pushed и pulled диагностики квадратичное и дважды копирует список.
   1. Сервер, который и шлёт, и отдаёт по pull (rust-analyzer: `cargo check` шлёт, собственный анализ по pull, `crates/ide-lsp/src/pull.rs:1-5`), публикует диагностику файла.
   2. `combine` (`crates/ide-lsp/src/server.rs:1166-1182`) клонирует весь pushed-список и для каждой pulled-диагностики делает `items.contains(d)` — линейный поиск с глубоким сравнением `Diagnostic`. Это O(P×Q) на публикацию.
   3. Затем кладёт `items.clone()` в `diagnostics` и возвращает `items` — вторая полная копия.
   4. Здесь расходится: при push `combine` вызывается из `set_diagnostics` на потоке `jsonrpc-notify`, который доставляет и ответы на запросы (`crates/ide-jsonrpc/src/lib.rs:692-696`). Файл с тысячами предупреждений в обоих списках даёт миллионы глубоких сравнений и задерживает ответы completion и hover того же сервера. При pull `combine` вызывается из `set_pulled` (`pull.rs:244`) в async-задаче, там он держит только время задачи.

   Где именно проблема: дедупликация линейным поиском и лишняя копия результата.

4. Строка в stdout длиннее 8 КиБ вне сообщения рвёт соединение.
   1. `read_message_or_noise` читает строки заголовка через `take(MAX_HEADER_LINE = 8 КиБ).read_until(b'\n')` (`crates/ide-jsonrpc/src/lib.rs:45`).
   2. Строки до сообщения, которые не заголовки (вывод лаунчера, предупреждение JVM, обёртка печатает classpath), задуманы как шум и пропускаются (`lib.rs:60-64`, `lib.rs:78-82`).
   3. Здесь расходится: проверка длины на `lib.rs:56-58` стоит раньше проверки на шум. Строка шума от 8 КиБ без перевода строки в первых 8 КиБ даёт `InvalidData("header line too long")`. Читатель останавливается, транспорт закрывается, сервер считается упавшим. Перезапуски упираются в ту же строку и заканчиваются «Crashed repeatedly».

   Где именно проблема: жёсткая ошибка длины срабатывает и вне блока заголовков. Конкретного сервера, который печатает такую строку, мы не знаем.

## Что меняем

1. В `DocText::apply` после `replace_range` сканируем на переводы строк только вставленный участок (`start..start + text.len()`), а начала следующих строк сдвигаем на дельту в байтах. Для скана берём крейт `memchr`. Если по `review-lsp-keystroke-doc-copy` перейдём на rope, этот пункт закрывается вместе с ним.
2. В `release_transient` при `t.generation != generation` возвращаем false и запись не трогаем: удержание вызывающего принадлежит уже ушедшему экземпляру.
3. В `combine` дедуплицируем через `HashSet` по хешу `(range, severity, code, source, message)`. Объединённый список храним как `Arc<Vec<Diagnostic>>`, чтобы карта и возвращаемое значение делили одну копию.
4. В `read_message_or_noise`, пока заголовков ещё не было (`!saw_any`) и строка не заголовок, дочитываем до `\n` (с лимитом, например `MAX_MESSAGE_LEN`), отдаём обрезанное начало в `on_noise` и продолжаем. Жёсткую ошибку оставляем только внутри блока заголовков.

## Не меняется

- Результат `DocText::apply` и индекс строк (пункт 1), набор и порядок показываемой диагностики (пункт 3).
- Владение временными файлами в пределах одного поколения (пункт 2).
- Обработка шума короче 8 КиБ и ошибки внутри блока заголовков (пункт 4).

## Критерий проверки

1. `pnpm perf:rust`, `lsp/did_change_incremental_1mb` до и после; корректность — юнит-тесты `text.rs`. Не измеряли.
2. Юнит-тест в тестах `server.rs`: `hold_transient(p, 1)`, `hold_transient(p, 2)`, `release_transient(p, 1)`; между шагами `suppresses_diagnostics(p)` остаётся true, затем `release_transient(p, 2)` возвращает true. Не писали.
3. Criterion-бенч `Server::set_pulled` на 3000 + 3000 диагностик до и после; тест, что состав объединённого списка не изменился. Не измеряли.
4. Юнит-тест в `crates/ide-jsonrpc/src/tests.rs`: на вход `"x".repeat(20_000) + "\n"`, затем корректное сообщение; сообщение читается. Не писали.

## Открытые вопросы

- Пункт 1: заметен ли выигрыш при текущих размерах файлов, не мерили. Возможно, проще сразу делать rope.
- Пункт 2: гонку не воспроизводили, ход событий восстановлен по коду.
- Пункт 3: ключ хеша должен совпадать с тем, что сейчас считает равенство `Diagnostic` (там сравниваются и `related_information`, и `data`). Не потеряем ли мы различия, если ключ уже? Не проверяли.
- Пункт 4: реальный сервер с такой строкой нам не известен; стоит ли делать до первого отчёта?

## Текст для GitHub issue

### Issue 1

Title: LSP: DocText::apply rescans the rest of the document after every edit

**Summary**

Each incremental edit applied to the LSP manager's text copy rescans every byte from the edited line to the end of the document to rebuild line starts, under the global `docs` lock. Confirmed by reading the code; the cost was not measured.

**Mechanism**

1. `sync_change` applies each change with `DocText::apply` (`crates/ide-lsp/src/lib.rs:2180`) under the `docs` lock.
2. `apply` (`crates/ide-lsp/src/text.rs:95-104`) calls `String::replace_range`, then `reindex_from(range.start.line + 1)` (`text.rs:58-74`), which truncates the line index and scans to the end of the text.
3. The scan uses a hand-written `memchr` that is `iter().position` (`text.rs:185-187`), not the SIMD `memchr` crate.
4. Typing near the top of a large file costs O(file size) per change. `lsp/did_change_incremental_1mb` edits line 0 of a 1 MB file, but it is `OBSERVE_ONLY` in `perf/lib/rust.ts:60` and has no budget.

**Expected vs actual**

- Expected: cost proportional to the edit plus a cheap shift of later line starts.
- Actual: full byte scan of the document tail on every edit.

**Proposed fix**

After `replace_range`, scan only the inserted region (`start..start + text.len()`) for newlines and shift the following line starts by the byte delta. Use the `memchr` crate for the region scan. A rope would also solve this.

**How to verify**

`pnpm perf:rust`, `lsp/did_change_incremental_1mb` before and after; `text.rs` unit tests for correctness. Not measured.

### Issue 2

Title: LSP: transient-file bookkeeping breaks when a references search overlaps a server restart

**Summary**

If two searches hold the same transient file across a server restart, the older search's release decrements the newer instance's entry. The file then stays open on the server with no owner, and its diagnostics leak into the Problems view. Confirmed in code; not reproduced.

**Mechanism**

1. Search A holds file `F` on generation 1: entry `{holders: 1, generation: 1}`.
2. The server restarts while A is still running.
3. Search B calls `hold_transient(F, 2)` (`crates/ide-lsp/src/server.rs:973-990`); generations differ, so the entry becomes `{holders: 1, generation: 2}` and B sends `didOpen`.
4. A finishes; `TransientFiles::drop` (`crates/ide-lsp/src/scope.rs:593-606`) calls `release_transient(F, 1)` (`server.rs:998-1016`). It decrements B's entry to 0, `close` is false (2 != 1), and the entry is removed.
5. B finishes; `release_transient(F, 2)` finds no entry and returns false, so no `didClose` is sent.
6. With no entry, `suppresses_diagnostics(F)` is false and the server's diagnostics for `F` reach Problems until the next restart.

**Expected vs actual**

- Expected: a release from a retired generation does not affect the current generation's holders; B sends `didClose`.
- Actual: B's hold is consumed by A, `F` stays open on the server, its diagnostics are shown.

**Proposed fix**

In `release_transient`, return false without touching the entry when `t.generation != generation`.

**How to verify**

Unit test: `hold_transient(p, 1)`, `hold_transient(p, 2)`, `release_transient(p, 1)`; `suppresses_diagnostics(p)` stays true; then `release_transient(p, 2)` returns true. Not written.

### Issue 3

Title: LSP: combining pushed and pulled diagnostics is quadratic and clones the list twice

**Summary**

`Server::combine` dedupes pulled diagnostics against pushed ones with a linear `contains` and stores and returns two full copies. For pushed diagnostics this runs on the per-peer notification thread, which also delivers responses. Confirmed in code; cost not measured.

**Mechanism**

1. A server that both pushes and is pulled (rust-analyzer, see `crates/ide-lsp/src/pull.rs:1-5`) publishes a file's diagnostics.
2. `combine` (`crates/ide-lsp/src/server.rs:1166-1182`) clones the pushed list, then runs `items.contains(d)` for every pulled diagnostic: O(P×Q) deep comparisons.
3. It stores `items.clone()` and returns `items`: a second full copy.
4. On push, `combine` is called from `set_diagnostics` on the `jsonrpc-notify` thread, which also completes responses (`crates/ide-jsonrpc/src/lib.rs:692-696`). Thousands of warnings in both lists delay completion and hover answers from the same server. On pull, it is called from `set_pulled` (`pull.rs:244`) on an async task.

**Expected vs actual**

- Expected: near-linear merge, one stored copy.
- Actual: quadratic merge and two copies per publication.

**Proposed fix**

Dedupe with a `HashSet` keyed by a hash of `(range, severity, code, source, message)` (checking that this matches the current equality semantics), and store the combined list as `Arc<Vec<Diagnostic>>` shared by the map and the return value.

**How to verify**

A criterion bench of `Server::set_pulled` with 3000 + 3000 diagnostics, before and after, plus a test that the combined list is unchanged. Not measured.

### Issue 4

Title: jsonrpc: a non-header stdout line longer than 8 KiB before a message kills the connection

**Summary**

Non-header output before a message is meant to be tolerated as noise, but a noise line of 8 KiB or more without a newline in its first 8 KiB fails with `header line too long`, closes the transport, and the server is reported as crashed (then "Crashed repeatedly"). The code path is confirmed; no specific server is known to print such a line.

**Mechanism**

1. `read_message_or_noise` reads header lines with `take(MAX_HEADER_LINE = 8 KiB).read_until(b'\n')` (`crates/ide-jsonrpc/src/lib.rs:45`).
2. Non-header lines before a message are passed to `on_noise` (`lib.rs:60-64`, `lib.rs:78-82`).
3. The length check at `lib.rs:56-58` runs before the noise check, so a long noise line returns `InvalidData("header line too long")`, the reader stops and the server is treated as crashed. Restarts hit the same line again.

**Expected vs actual**

- Expected: a long launcher/JVM line before the first message is logged as noise and the message is read.
- Actual: the connection is closed and the server ends up "Crashed repeatedly".

**Proposed fix**

When no header has been seen yet (`!saw_any`) and the line is not a header, keep consuming until `\n` (bounded, e.g. by `MAX_MESSAGE_LEN`), pass the truncated prefix to `on_noise`, and continue. Keep the hard error only inside a header block.

**How to verify**

Unit test in `crates/ide-jsonrpc/src/tests.rs`: feed `"x".repeat(20_000) + "\n"` followed by a valid framed message and assert the message is read. Not written.

## Решение

- Решение: берём с поправкой. При apply разбить на отдельные PR по пунктам.
- Приоритет: P1, сложность M суммарно
- Что поправить в proposal перед apply: см. пункты ниже. Для производительности нужны сопоставимые замеры и доказательство неизменности результатов; бюджеты автоматически не менять; UTF-16 и нулевую нумерацию сохранить, включая символы вне BMP.
- Порядок и зависимости: пункт 1 параллельно с review-lsp-keystroke-doc-copy (общий benches/did_change.rs) и лучше раньше rope. Пункт 3 после review-lsp-stale-generation-notifications (общие server.rs, handler.rs, pull.rs). Пункт 4 независим логически, но ide-jsonrpc/src/lib.rs координировать с очередью из review-lsp-hung-server-unbounded-queue, review-net-minor-fixes и review-net-ws-unbounded-queue.
- Не проверено: реальный сервер с длинным stdout не установлен; задержки не измерены.

Пункты:

- 1, DocText::apply: берём. P1, M. Полный пересчёт хвоста подтверждён при обычном редактировании больших файлов. Пересчитывать изменённый участок и сдвигать индексы, сохранить UTF-16, CRLF и многострочные замены. Риск средний.
- 2, release_transient: переносим в review-lsp-transient-open-under-docs-lock (слияние). P2, S. Проверять поколение до изменения счётчика; защитить hold_transient от запоздавшего старого поколения.
- 3, combine: берём с поправкой. P2, M. Узкий ключ может объединить разные диагностики: использовать индекс кандидатов с проверкой полного равенства и сохранением порядка. Arc<Vec<_>> потребует изменить потребителей emit_diagnostics, пользу измерить отдельно. Риск средний.
- 4, длинный stdout: берём с поправкой. P2, S. Пропускать только распознанный шум до заголовков, потоково и с конечным лимитом, без накопления 256 МиБ. Ошибка на 8 КиБ подтверждена. Риск средний.

## Итог

2026-12-22. Живых пунктов не осталось. Сверяли с upstream/main 87f5a2882.

- Пункт 1 (`DocText::apply`): исправлен в #11458 (0b6bd87d6), `reindex_edit` сканирует только вставленный участок.
- Пункт 2 (временно открытые файлы): исправлен в #11604 (6373c91ba). `release_transient` выходит при `t.generation != generation`, `hold_transient` не даёт старому поколению заменить новое (`crates/ide-lsp/src/server.rs:1129-1176`).
- Пункт 3 (`combine`): не стоит делать. Ошибки в main нет: `items.contains(d)` сравнивает `Diagnostic` целиком, вместе с `related_information` и `data` (`server.rs:1326`). Остаётся квадратичный поиск, заметный только при тысячах диагностик одного файла в обоих списках; замера нет.
- Ветка `fix/review-lsp-combine-diagnostics` (8a7b208f1) относится к пункту 3. Результат `combine` она не меняет, её тест проходит и на старом коде, а описание коммита говорит об ошибке, которой в main не было. На каждую публикацию она копирует строки всех диагностик в ключи, и на обычных коротких списках может оказаться медленнее. До PR не доводим.
- Пункт 4 (длинная строка до первого заголовка): исправлен в #11568 (1cff67937).
