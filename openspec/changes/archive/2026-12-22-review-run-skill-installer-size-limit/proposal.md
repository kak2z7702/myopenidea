# Ограничивать размер файла навыка во время загрузки через raw.githubusercontent.com

Тип — устойчивость (защита от слишком больших файлов). Severity low: в постановке была medium, понизили после проверки, объяснение ниже. Нашли статическим ревью по снимку main, ничего не запускали.

## Проблема

Установщик навыков читает каждый файл через GitHub Blob API с лимитом размера. Если API не ответил, он берёт файл с raw.githubusercontent.com, и в этой ветке лимит срабатывает только после того, как файл целиком скачан на диск и прочитан в память.

1. `install` у навыка получает дерево репозитория через GitHub API (`git_tree`, `crates/ide-agent/src/skill_installer.rs:240-249`) и проверяет сумму заявленных размеров файлов против `max_subtree_bytes` (`:778-785`).
2. Для каждого файла цикл вызывает `read_blob` с лимитом `MAX_SINGLE_BLOB_BYTES.min(max_subtree_bytes - actual_total)`, то есть не больше 1 МиБ (`:803-809`, константа `:30`).
3. `read_blob` сначала идёт в Blob API через `get_github_json` с лимитом `json_limit`. Там лимит настоящий: `get_text_attempt` читает stdout curl через `take(limit)` и рвёт трубу на превышении (`crates/ide-tools/src/process.rs:764-776`).
4. Если Blob API вернул ошибку (например, кончился анонимный лимит GitHub в 60 запросов в час), `read_blob` идёт на `https://raw.githubusercontent.com/{owner}/{repo}/{git_ref}/{path}` и вызывает `self.raw_http.download(&raw_url, tmp.path(), Some(max_bytes), cancel, &silent)` (`crates/ide-agent/src/skill_installer.rs:350-355`).
5. Здесь расходится: в `Http::download` параметр `size` — это ожидаемый размер для прогресса. Он доходит только до `progress_event(bytes, size)` (`crates/ide-tools/src/process.rs:801-808`, `:905-911`, `:920-928`). Ни `--max-filesize`, ни обрыва по размеру в `fetch` нет (`:867-884`). curl пишет файл целиком, пока сервер отдаёт данные.
6. Потом `read_blob` делает `std::fs::read(tmp.path())` и только после этого сравнивает длину с `max_bytes` (`crates/ide-agent/src/skill_installer.rs:356-359`). Слишком большой файл сначала целиком ложится на диск во временную папку, затем целиком в память.

Почему severity low, а не medium:

- Заявленные размеры из дерева мы уже проверили на шаге 1, и GitHub их не завышает и не занижает.
- Raw-URL берёт файл по `git_ref`, а не по SHA блоба. Большой файл придёт, только если ref сдвинулся между шагами 1 и 4 на коммит, где по этому пути лежит большой файл. Это значит злонамеренный или очень неудачно совпавший force-push. Комментарий в коде (`:362`) этот сдвиг уже учитывает, и подмену содержимого ловит проверка SHA (`:363-368`), но уже после загрузки.
- Raw-хост GitHub отдаёт файлы ограниченного размера; точный предел не проверяли.

Где именно проблема: `skill_installer.rs:355` передаёт лимит в параметр, который управляет только прогрессом, и реальная проверка размера стоит после полной загрузки.

## Что меняем

- Даём `Http::download` настоящий лимит: отдельный параметр `max_bytes` (curl `--max-filesize` плюс проверка размера файла в цикле опроса, раз `--max-filesize` не работает, когда сервер не прислал `Content-Length`), с обрывом загрузки и удалением файла.
- Либо в `read_blob` читаем raw-файл через `get_text_limited` / аналог для байтов, где лимит уже работает через `take(limit)`. Файлы навыков маленькие, временный файл им не нужен.
- Проверку после чтения оставляем как вторую линию.

## Не меняется

- Лимиты `MAX_SINGLE_BLOB_BYTES` и `MAX_SKILL_SUBTREE_BYTES`.
- Порядок «сначала Blob API, потом raw» и проверка SHA блоба.
- Поведение `Http::download` для установщиков инструментов, где `size` нужен для прогресса.

## Критерий проверки

Юнит-тест на фальшивом фетчере или локальном HTTP-сервере: Blob API отвечает ошибкой, raw-URL отдаёт поток больше `max_bytes`. Ожидаем ошибку о превышении лимита, а записанный на диск объём не больше `max_bytes` плюс один буфер. Пока не писали и не запускали.

## Открытые вопросы

- Какой вариант берём: лимит в `Http::download` (пригодится и другим вызовам) или чтение raw через уже лимитированный путь? Навскидку второй проще и локальнее.
- Используют ли другие вызовы `Http::download` `size` как лимит по ошибке, не проверяли (искали только в `skill_installer.rs`).

## Текст для GitHub issue

Title: Skill installer's raw GitHub fallback does not enforce the file size limit during download

**Summary**

When the GitHub Blob API fails, `GitHubHttpFetcher::read_blob` falls back to `raw.githubusercontent.com` and calls `Http::download(.., Some(max_bytes), ..)`. That `size` argument only drives progress reporting; nothing stops the transfer at `max_bytes`. The limit is checked only after the whole file has been written to a temp file and read into memory.

**Mechanism**

1. The skill tree is listed via the GitHub API and the sum of declared sizes is checked against `max_subtree_bytes` (`crates/ide-agent/src/skill_installer.rs:240-249`, `:778-785`).
2. Each file is read with `read_blob(.., MAX_SINGLE_BLOB_BYTES.min(..), ..)`, at most 1 MiB (`:803-809`, `:30`).
3. The Blob API path enforces the limit while reading (`get_text_attempt` uses `take(limit)`, `crates/ide-tools/src/process.rs:764-776`).
4. If the Blob API fails (for example the anonymous rate limit), the fallback downloads `raw.githubusercontent.com/{owner}/{repo}/{git_ref}/{path}` with `self.raw_http.download(&raw_url, tmp.path(), Some(max_bytes), cancel, &silent)` (`crates/ide-agent/src/skill_installer.rs:350-355`).
5. In `Http::download`/`fetch`, `size` is only passed to `progress_event` (`crates/ide-tools/src/process.rs:801-808`, `:905-911`, `:920-928`); curl gets no `--max-filesize` and the poll loop does not check the size (`:867-884`).
6. `read_blob` then does `std::fs::read(tmp.path())` and compares the length with `max_bytes` (`crates/ide-agent/src/skill_installer.rs:356-359`).

**Expected vs actual**

- Expected: the fallback stops downloading once the file exceeds `max_bytes`.
- Actual: the file is downloaded and read into memory in full, then rejected.

**Impact**

Low. Declared tree sizes are already checked, and the raw URL serves a different (larger) file only if `git_ref` moved between listing the tree and fetching the file, for example after a force-push. The blob SHA check catches the content mismatch, but only after the download.

**Proposed fix**

Either read the raw fallback through a size-limited path (like `get_text_limited`, which already stops at the limit), or give `Http::download` a real `max_bytes` (curl `--max-filesize` plus a size check in the poll loop, since `--max-filesize` does not apply without `Content-Length`) that aborts and deletes the partial file. Keep the post-read check as a second line of defence.

**How to verify**

Unit test with a fake fetcher or a local HTTP server: the Blob API fails, the raw URL streams more than `max_bytes`; expect a size-limit error and no more than `max_bytes` plus one buffer written to disk. Found by code reading; not reproduced, test not written yet.

## Решение

- Решение: берём с поправкой
- Приоритет: P2, сложность S
- Что поправить в proposal перед apply:
  - Условие про force-push ошибочно. Лимит навыка 2 МиБ, отдельного файла 1 МиБ, файл между этими величинами проходит суммарную проверку даже при неизменном ref. Отсутствующий `size` считается нулём.
  - Сделать ограниченное чтение байтов через существующий `get_text_attempt`, без преобразования бинарных файлов в строку. Проверку SHA сохранить, превышение лимита отличать от отмены.
  - `Http::download` использует `size` только для прогресса, raw fallback сначала скачивает весь файл и вызывает `std::fs::read`.
- Порядок и зависимости: файлы `ide-agent/skill_installer.rs`, `ide-tools/process.rs`. Параллельно с установщиками, изменения `process.rs` согласовать (там же `review-run-minor-fixes` пункты 1 и 5). Отдельно от пункта 4 (докачка архивов).
- Не проверено: нет отдельных замечаний, кроме статической проверки.

## Итог

Дата: 2026-12-22. Вердикт: не стоит делать.

Код прежний: `size` в `Http::download` нужен только для прогресса, проверка стоит после загрузки (`crates/ide-agent/src/skill_installer.rs:355-359`). Но вреда почти нет:

- размеры из дерева GitHub проверяются заранее, больше 2 МиБ на навык не пройдёт (`skill_installer.rs:778-785`);
- запасной путь через raw включается, только когда Blob API вернул ошибку;
- если ref не сдвинулся, лишней загрузки не больше 2 МиБ; если сдвинулся, её ограничивает предел GitHub на размер файла (по памяти, 100 МБ, не проверяли);
- лишний файл лежит во временной папке и удаляется, установка заканчивается понятной ошибкой.

Правка затронула бы общий загрузчик инструментов, риск больше пользы.
