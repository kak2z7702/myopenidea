# Ограничить, сколько текста файла `< file` уходит в UI и историю HTTP-клиента

Тип — производительность (память). Severity по ревью — medium.

## Проблема

Нашли при статическом ревью снимка `main`. Путь по коду подтверждён, память не замеряли.

1. В запросе тело подключает файл: `< ./data/export.json`, текстовый файл UTF-8 на 500 МБ.
2. Подготовка запроса создаёт `Budget::unlimited` (`crates/ide-http/src/lib.rs:270`). `fill_body` читает файл через `Budget::read` (`crates/ide-http/src/exec.rs:264-315`), а это `read_limited(path, u64::MAX)` (`crates/ide-http/src/budget.rs:82-84`). Лимита нет ни по бюджету, ни по размеру, все 500 МБ читаются в память.
3. `push_file` видит валидный UTF-8 и кладёт файл как текстовый кусок (`crates/ide-http/src/body.rs:33-38`). Бинарные файлы показываются строкой `< path`, а текстовые хранятся целиком.
4. `RequestBody` сериализуется как `display()`, то есть с полным текстом (`body.rs:15-19, 57-71`). `request_to` на каждый шаг редиректа собирает новую копию тела через `body.to_bytes()` (`exec.rs:476`). `http_execute` клонирует весь `HttpExchange` для истории (`crates/ide-host/src/ops/http.rs:139-145`).
5. Здесь расходится: 500 МБ текста сериализуются дважды — в IPC-ответ для webview (`PreparedRequest.body`) и в JSON-файл истории в папке данных проекта, на каждый запуск, до 100 записей. Webview разбирает JSON-строку в 500 МБ.

Где именно проблема: текст подключённого файла без ограничения попадает в то, что видит пользователь и что пишется в историю, хотя для отправки он нужен, а для показа нет.

## Что меняем

- Для показа и истории храним не больше заданного объёма: для файлов больше порога пишем `< path` и первые N КБ, как уже делаем для бинарных файлов.
- Большие файлы отправляем потоком в reqwest (`Body::wrap_stream` из файла), а не читаем в память целиком.
- Копию тела для редиректа держим как `Bytes` (дешёвый clone), а не как новый `Vec<u8>` на каждый шаг.

## Не меняется

- На сервер уходят те же байты, что и сейчас, полностью.
- Небольшие текстовые файлы по-прежнему видны в превью целиком (порог выбираем так, чтобы обычные JSON-тела не резались).
- Отображение бинарных файлов как `< path`.

## Критерий проверки

Тест в `crates/ide-http/tests/file_body.rs`: текстовый файл в 20 МБ уходит на тестовый сервер полностью, а сериализованный `PreparedRequest` и запись истории остаются меньше фиксированного размера. Память и время не замеряли.

## Открытые вопросы

- Какой порог и сколько показывать? Навскидку 1 МБ и первые 64 КБ, но это решение по продукту, не проверяли, как это делает IntelliJ.
- Соседний change `http-body-file-project-boundary` — это открытый PR #10743 (одобрен, ждёт слияния). Он про то, откуда можно читать файл `< file`: проверять, что итоговый путь внутри проекта, до чтения. Наш change про то, сколько прочитанного держим в памяти и пишем в UI и историю. Это не дубль: файл внутри проекта тоже может быть на 500 МБ, а запрет внешних путей объём не ограничивает. Пересекаются они по коду: оба правят `fill_body` (`exec.rs:264-315`) и чтение через `Budget::read`. Если делать оба, удобнее делать по очереди, сначала границу проекта, потом размер, чтобы не конфликтовать в одном месте.
- Потоковая отправка ломает повтор тела при редиректе 307/308 (поток нельзя перечитать). Нужно либо перечитывать файл на каждом шаге, либо для больших файлов не повторять тело. Не прорабатывали.

## Сверка 2026-12-22

Живо, польза низкая или средняя: файлы на сотни мегабайт в теле запроса редки, но и на десятках мегабайт каждый запуск пишет полную копию в историю, до 100 записей. Сверяли по upstream/main 87f5a2882, память не замеряли. Начинать после слияния PR #10743: он переписывает `fill_body` и `tests/file_body.rs`.

## Текст для GitHub issue

Title: HTTP Client: a text file included as `< file` has no size limit and is copied in full into the UI response and every history entry

**Summary**

A request body that includes a UTF-8 file (`< ./data.json`) reads the whole file into memory with no limit, keeps it as text, and serialises it in full both into the IPC response to the webview and into each history entry (up to 100). Binary files are already shown as `< path`; text files are not. Confirmed by static review; memory not measured.

**Mechanism**

1. A request has `< ./data/export.json`, a 500 MB UTF-8 file.
2. Preparation uses `Budget::unlimited` (`crates/ide-http/src/lib.rs:270`); `fill_body` (`crates/ide-http/src/exec.rs:264-315`) calls `Budget::read` = `read_limited(path, u64::MAX)` (`crates/ide-http/src/budget.rs:82-84`). The whole file is read.
3. `push_file` stores valid UTF-8 as a text chunk (`crates/ide-http/src/body.rs:33-38`).
4. `RequestBody` serialises as `display()`, which includes the full text (`body.rs:15-19, 57-71`). `request_to` builds a fresh `Vec` via `body.to_bytes()` for each redirect hop (`exec.rs:476`). `http_execute` clones the whole `HttpExchange` for history (`crates/ide-host/src/ops/http.rs:139-145`).
5. The 500 MB text goes into the IPC response (`PreparedRequest.body`) and into the history JSON on disk for every run; the webview parses a 500 MB JSON string.

**Expected vs actual**

- Expected: the full file is sent; the UI and history keep a bounded preview.
- Actual: the full text is held several times in memory, sent to the webview and written to history.

**Proposed fix**

- For files over a threshold, keep `< path` plus the first N KB for display and history, as is already done for binary files.
- Stream large files to reqwest (`Body::wrap_stream` from the file) instead of reading them into memory (needs a plan for re-sending on 307/308).
- Keep the per-hop body as `Bytes` instead of a new `Vec<u8>`.

Related but separate: the project-boundary check for `< file` paths is tracked in its own change; this issue is only about size.

**How to verify**

Test in `crates/ide-http/tests/file_body.rs`: a 20 MB text include is sent in full, while the serialised `PreparedRequest` and the history entry stay under a fixed size. Not measured.

## Решение

- Решение: берём с поправкой, ждёт мейнтейнера (needs-decision: порог отображения и содержимое истории меняют поведение). Делать после существующего change `http-body-file-project-boundary`.
- Приоритет: P1, сложность L
- Что поправить в proposal перед apply:
  - `to_curl` использует `body.display()`, а предпросмотр для pre-request script идёт через отдельный бюджет. Глобальная обрезка `display()` изменит скопированную команду и результат скрипта, поэтому обрезку делать только для UI и истории.
  - Повторное чтение файла после подтверждения MCP может изменить отправляемые байты. Повтор тела нужен и для 301/302 (метод и тело сохраняются на всех статусах, кроме 303).
  - Риск высокий.
- Порядок и зависимости: сначала `http-body-file-project-boundary` (общие `fill_body`, чтение файла, подготовка запроса), затем `review-data-http-redirect-origin-check`, затем этот change; общий `exec.rs` (`execute`, `request_to`), параллельно ограниченно. С `review-data-http-history-main-thread` разные основные функции, после правок `ops/http.rs` параллельно возможно. С `review-data-http-handlers-blocking` согласовать владение `PreparedRun` и `HttpExchange` (`ide-http/src/lib.rs`). Новые тексты в `en.json` и `zh.json`, нужны OpenSpec deltas.
- Не проверено: оптимальность порогов; реальные задержки и расход памяти.

### Принятое решение

- Вариант: ограничить представление и сохранить повторяемое тело, поэтапно. Сначала ограниченное представление для UI и истории с явной отметкой об обрезке, затем повторяемая отправка. Начальные пороги от Codex: 1 МиБ и предпросмотр 64 КиБ.
- Почему: предсказуемая память и корректные редиректы; вариант «только представление» оставляет большие выделения при отправке, а запрет больших файлов ломает загрузки.
- Что подтвердить мейнтейнеру: пороги (оптимальность не проверяли), состав истории и отметку об обрезке.
