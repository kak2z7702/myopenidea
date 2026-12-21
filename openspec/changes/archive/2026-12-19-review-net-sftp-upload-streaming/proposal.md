# Стримить загрузку по SFTP в Deployment и отменять её посреди файла

Тип — производительность и надёжность. Находка статического ревью, severity medium. Мы читали код main, ничего не запускали и память не измеряли.

## Проблема

1. Пользователь запускает Deployment › Upload или Sync для папки, где лежит большой файл: толстый JAR/WAR, датасет, архив образа на несколько гигабайт.
2. `Deployment::upload` (`crates/ide-remote/src/deploy.rs:252-274`) для каждого файла зовёт `RemoteFs::upload`, а для SFTP это `SftpFs::upload` (`crates/ide-ssh/src/sftp.rs:183-187`). Он читает весь локальный файл в `Vec<u8>` через `tokio::fs::read` и только потом пишет.
3. `SftpFs::write` (`sftp.rs:166-181`) открывает удалённый файл через `sftp.create(path)`. Это сразу обрезает существующий файл на сервере до нуля, затем идёт `write_all`.
4. Пользователь жмёт Cancel. `self.cancel` проверяется только перед следующим файлом (`deploy.rs:260`). Текущий файл грузится до конца.
5. Здесь расходится с ожиданием в трёх местах. Пиковая память равна размеру самого большого файла. Cancel на медленном канале ничего не делает минутами. Если загрузка оборвалась, на сервере остаётся обрезанный файл, потому что писали сразу поверх цели.
6. Скачивание в `Deployment::download` (`deploy.rs:308-323`) и в Sync (`deploy.rs:422`) идёт через `RemoteFs::download`, а `SftpFs::download` (`sftp.rs:228-230`) создаёт новый `CancellationToken` вместо токена деплоя. Само скачивание уже стримится и чистит частичный файл (`download_cancellable`, `sftp.rs:241-...`), но отменить его посреди файла нельзя.

Для сравнения: FTP-загрузка уже стримит файл (`crates/ide-ssh/src/ftp.rs:300-307`), а `SftpFs::upload_new` стримит через `copy_stream` с токеном отмены (`sftp.rs:190-218`).

Где именно проблема: `SftpFs::upload` читает файл целиком и пишет прямо в целевой путь, а деплой не передаёт свой токен отмены ни в загрузку, ни в скачивание.

## Что меняем

- `SftpFs::upload` стримит файл через `copy_stream` с токеном отмены, как `upload_new`.
- Пишем во временное имя рядом с целью и на успехе переименовываем его поверх цели. При ошибке или отмене удаляем временный файл.
- Добавляем в `RemoteFs` вариант загрузки с токеном (или передаём токен в `upload`), и `Deployment` передаёт свой `self.cancel`.
- `Deployment::download` и Sync зовут `RemoteFs::download_cancellable` с токеном деплоя.

## Не меняется

- Набор файлов, маппинг путей, исключения и отчёт `TransferReport`.
- Сохранение времени модификации (`preserve_time`).
- FTP и локальный режим. Отмену посреди файла для FTP-загрузки здесь не делаем.

## Критерий проверки

- Тест в `ide-remote` с тестовым SSH-сервером из `crates/ide-ssh/src/testing.rs`: отменяем загрузку большого файла посреди передачи и проверяем, что вызов быстро вернулся, а старый файл на сервере остался целым.
- Тест: загрузка оборвалась ошибкой, на сервере нет ни обрезанной цели, ни временного файла.
- Пиковую память при загрузке файла на 2 ГБ можно снять по RSS до и после. Не измеряли.

## Открытые вопросы

- Как переименование поверх цели ведёт себя на SFTP-серверах без `posix-rename@openssh.com` (обычный `rename` может отказать, если цель существует) — не проверяли. Возможно, понадобится удалить цель перед переименованием.
- Права файла: при записи во временное имя и переименовании права цели могут смениться на права нового файла. Нужно ли переносить права старого файла — решим при реализации.

## Текст для GitHub issue

Title: Deployment SFTP upload reads whole files into memory, truncates the target first and can't be cancelled mid-file

**Summary**

Deployment uploads over SFTP load each file fully into memory, truncate the remote file before writing, and only check for cancellation between files. A large artifact means high peak memory, an unresponsive Cancel, and a truncated file on the server if the upload fails. Found by static review; not measured.

**Mechanism**

1. Deployment > Upload / Sync runs `Deployment::upload` (`crates/ide-remote/src/deploy.rs:252-274`), which calls `RemoteFs::upload` per file.
2. `SftpFs::upload` (`crates/ide-ssh/src/sftp.rs:183-187`) does `tokio::fs::read(local)` into a `Vec<u8>`, then calls `write`.
3. `SftpFs::write` (`sftp.rs:166-181`) opens the target with `sftp.create(path)`, which truncates it, then `write_all`.
4. Cancellation is checked only before the next file (`deploy.rs:260`).
5. Downloads (`deploy.rs:308-323`, `:422`) go through `SftpFs::download` (`sftp.rs:228-230`), which passes a fresh `CancellationToken` to `download_cancellable` instead of the deployment's token. The download itself already streams.

For comparison, FTP upload streams the file (`crates/ide-ssh/src/ftp.rs:300-307`) and `SftpFs::upload_new` uses `copy_stream` with a cancel token.

**Expected vs actual**

- Expected: memory use independent of file size; Cancel stops the current transfer promptly; a failed upload leaves the previous remote file intact.
- Actual (by code reading): peak memory equals the largest file; Cancel waits for the current file to finish; a dropped upload leaves a truncated target.

**Proposed fix**

- Stream `SftpFs::upload` with `copy_stream` and the deployment's `CancellationToken`.
- Write to a temporary name next to the target and rename over the target on success; remove the temp file on error or cancel.
- Pass the deployment's token to `download_cancellable` for downloads and Sync.

**How to verify**

- An `ide-remote` test using the in-process SSH server (`crates/ide-ssh/src/testing.rs`): cancel during a large upload, assert the call returns promptly and the old remote file is intact; fail an upload, assert no truncated target or temp file remains.
- Peak RSS for a 2 GB upload before/after: not measured.
- Open question: behaviour of rename-over-existing on SFTP servers without `posix-rename@openssh.com` was not checked.

## Решение

- Решение: берём с поправкой
- Приоритет: P0 (возможна потеря существующего файла), сложность M
- Что поправить в proposal перед apply:
  - Защитить обе стороны передачи. `download_cancellable` создаёт локальный файл поверх существующего и удаляет его при ошибке, поэтому простая передача токена отмены сделает Cancel способом потерять локальную копию.
  - Писать в уникальный временный файл с эксклюзивным созданием, после успешного закрытия безопасно заменять цель. Старую цель перед rename не удалять. Сохранить права, время, семантику симлинков и отчёт об отмене. FTP и Local не затрагивать.
  - Для тестов расширить тестовый сервер `ide-ssh/src/testing.rs`: он использует `std::fs::rename`, это не доказывает совместимость со всеми SFTP-серверами.
  - Риск высокий.
- Порядок и зависимости: в первой очереди. Можно параллельно с секретами и остальными задачами: crate `ide-ssh` общий, исходники отдельные.
- Не проверено: точные флаги внешнего `sftp.create`; поддержка замены существующей цели разными SFTP-серверами; скорость отмены и RSS.
