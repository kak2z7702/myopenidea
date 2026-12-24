# Задачи

Crate: `ide-http` (тесты и код). `ide-host` не меняем, только гоняем его тесты MCP. Тесты, которые падают до исправления, идут первыми. Все новые тесты кладём в `crates/ide-http/tests/file_body.rs`, если не сказано иное; помощник `run` там уже запускает запрос с корнем `dir`.

## 1. Тесты, которые падают до исправления

- [x] 1.1 Тест «путь выше корня»: корень `project/`, рядом `secret.bin`, запрос `POST {{url}}/` с телом `< ../secret.bin`, `requests.http` в `project/`. Ждём ошибку подготовки с `../secret.bin` в тексте, и что тестовый сервер не принял ни одного соединения (таймаут `accept`). Нужна новая обвязка: `run` в тесте сейчас паникует на ошибке, поэтому добавить `run_err`, которая возвращает `IdeError`. Проверка: `cargo nextest run -p ide-http --test file_body a_body_file_above_the_project_is_refused` → тест падает до исправления (файл отправлен), проходит после.
- [x] 1.2 Тест «абсолютный путь вне проекта»: абсолютный путь к файлу во второй временной папке. Проверка: `cargo nextest run -p ide-http --test file_body an_absolute_body_file_outside_the_project_is_refused` → падает до, проходит после.
- [x] 1.3 Тест «символьная ссылка наружу» (`#[cfg(unix)]`): `project/link.bin` указывает на файл вне проекта. Проверка: `cargo nextest run -p ide-http --test file_body a_body_link_out_of_the_project_is_refused` → падает до, проходит после.
- [x] 1.4 Тест «переменная с внешним путём»: `@file = ../secret.bin`, тело `< {{file}}`. Проверка: `cargo nextest run -p ide-http --test file_body a_variable_body_path_is_checked_after_substitution` → падает до, проходит после.
- [x] 1.5 Тест «предпросмотр в скрипте»: запрос с `< {% request.variables.set("seen", request.body.tryGetSubstituted()); %}` и телом `< ../secret.bin`; через `ide_http::prepare` ждём ошибку, а содержимое `secret.bin` нигде не встречается ни в ошибке, ни в заголовках. Проверка: `cargo nextest run -p ide-http --test file_body a_script_preview_cannot_read_outside_the_project` → падает до, проходит после.
- [x] 1.6 Тест «cURL»: `ide_http::curl` для тела `< ../secret.bin` возвращает ошибку без содержимого файла. Проверка: `cargo nextest run -p ide-http --test file_body curl_refuses_a_body_file_outside_the_project` → падает до, проходит после.
- [x] 1.7 Тест «запрос вне проекта»: `requests.http` в папке вне корня, тело `< ./body.json` рядом с ним, `root` — другой каталог. Ждём отказ. Проверка: `cargo nextest run -p ide-http --test file_body a_request_outside_the_project_cannot_read_its_neighbours` → падает до, проходит после.
- [x] 1.8 Охранные тесты, которые проходят и до исправления и после (фиксируют то, что не меняется): файл внутри проекта уходит байт в байт (уже есть `a_file_body_is_sent_byte_for_byte`); ссылка внутри проекта на файл проекта уходит байтами цели (`#[cfg(unix)]`, новый); несохранённый буфер читает из корня (`unsaved_body_preview_and_request_use_the_project_root`, уже есть); `< {{dir}}/a.json` с переменной, ведущей внутрь проекта, уходит (новый). Проверка: `cargo nextest run -p ide-http --test file_body` → все охранные тесты зелёные до и после; падают только тесты 1.1–1.7 до исправления.

## 2. Реализация (crate `ide-http`)

- [x] 2.1 `crates/ide-http/src/exec.rs`: добавить структуру `BodyFiles { base_dir, boundary }` (поле `files` в `Substitution`) с конструктором, который один раз канонизирует `root.or(base_dir)`. Проверка: `cargo check -p ide-http --tests` → собирается, предупреждений о неиспользуемых полях нет.
- [x] 2.2 `fill_body` и `preview_substituted_body` (`exec.rs`): принять `&BodyFiles`; для `BodyPart::File` после подстановки канонизировать итоговый путь, сверить с границей, прочитать `Budget::read` по каноническому пути. Ошибка: ``body file `<как записано>` is outside the project or not found``. Без `boundary` файл не читаем. В `push_file` по-прежнему идёт путь как записан. Проверка: `cargo nextest run -p ide-http --test file_body` → тесты 1.1–1.4 и 1.6 проходят, охранные зелёные.
- [x] 2.3 `crates/ide-http/src/lib.rs` (`prepare_unchecked`): собрать `BodyFiles` из `base_dir` и `input.root` и передать в `Substitution` и в `PreRequestInput`. Проверка: `cargo nextest run -p ide-http --test file_body` → тесты 1.5 и 1.7 проходят.
- [x] 2.4 `crates/ide-http/src/pre_request.rs`: поле `files` в `PreRequestInput` и в снимке, `__subBody` (`:409`) передаёт `BodyFiles`; тестовые помощники и тест в `env.rs` собирают `BodyFiles` без корня. Проверка: `cargo nextest run -p ide-http` → весь crate зелёный.
- [x] 2.5 Сообщение об отсутствующем файле внутри проекта: если решение по вопросу 2 в design.md «сохранить `cannot read`», разделить случаи (канонизация проходит или файл внутри лексически). Иначе оставить общее сообщение. Проверка: тест `a_missing_body_file_in_the_project_is_not_found` в `file_body.rs` → проходит с тем сообщением, которое выбрали.

## 3. Соседние проверки и документация

- [x] 3.1 MCP не сломан: `cargo nextest run -p ide-host body_includes_must_stay_in_the_project` и `cargo nextest run -p ide-host mcp::http` → зелёные, `mcp/http.rs` не менялся.
- [x] 3.2 Остальные потребители: `cargo nextest run -p ide-http --test import_run --test pre_request_scripts --test response_handlers --test text_bodies` → зелёные.
- [x] 3.3 Документация: `docs/en/guide/http-client.mdx` (строка `Body`, `:46`) и `docs/zh/guide/http-client.mdx`: файл `< ./file` должен лежать в проекте, иначе запрос не отправляется. Проверка: `git diff --stat -- docs` → изменены обе страницы; `rg -n 'inside the project|项目' docs/en/guide/http-client.mdx docs/zh/guide/http-client.mdx` → формулировка есть на обеих.
- [x] 3.4 Формат и линт, один раз в конце: `cargo fmt --all` → без изменений в `git diff --stat` кроме правленых файлов; `cargo clippy -p ide-http -p ide-host --all-targets -- -D warnings` → без предупреждений.
- [x] 3.5 Полный прогон на итоговом коде (граница = корень проекта): `cargo nextest run -p ide-http` → 302/302; `cargo nextest run -p ide-host --no-fail-fast` → 2042 из 2044, два теста `distribution::*mirror*` получают HTTP 404 и так же падают на `upstream/main` (04cdc78e4). `git diff --stat -- src/bindings.ts` → пусто.

## 4. Закрытие

- [x] 4.1 Сверить дельту `specs/http-body-files/spec.md` с итогом: сценарии совпадают с тестами 1.1–1.8, формулировки описывают текущее состояние без истории, `openspec validate http-body-file-project-boundary` (или `openspec status --change http-body-file-project-boundary`) → без ошибок.
- [x] 4.2 Внести в `design.md` итоги по открытым вопросам 2 и 3 (что выбрали) и убрать из `tasks.md` и дельты то, что не сделали. Проверка: `rg -n '\[ \]' openspec/changes/http-body-file-project-boundary/tasks.md` → пусто, и нет `[x]` с пометкой «не проверено».
- [x] 4.3 Доска агентов и журнал: записать `done` на доску; один локальный коммит в worktree по просьбе пользователя, без push. Проверка: `git status --short openspec/changes/http-body-file-project-boundary` → ожидаемые файлы.
