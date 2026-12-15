# Не удалять рабочую копию инструмента, пока новая не поставилась

Тип — устойчивость. Severity medium. Нашли статическим ревью по снимку main, ничего не запускали.

## Проблема

Установщики Go, gem, .NET tool, venv и pip-target первым делом удаляют папку инструмента и только потом ставят новую версию. Если установка падает, старой рабочей версии уже нет.

1. Пользователь раньше поставил инструмент, и он работает. Например, `gopls` через `go install`, `solargraph` через gem, `csharp-ls` через `dotnet tool`, Python-сервер в venv.
2. Пользователь жмёт Install или Reinstall ещё раз, или установку запускает смена версии языкового сервера. `Tools::install_for_runtime` вызывает установщик метода.
3. Установщик сразу удаляет папку инструмента:
   - `install_go` — папку `bin` (`crates/ide-tools/src/lib.rs:1223-1227`);
   - `install_gem` — всю папку (`crates/ide-tools/src/lib.rs:1284-1286`);
   - `install_dotnet_tool` — всю папку (`crates/ide-tools/src/lib.rs:1326-1330`);
   - `install_venv` — всю папку (`crates/ide-tools/src/lib.rs:1465-1468`);
   - `install_pip_target` — всю папку (`crates/ide-tools/src/lib.rs:1575-1576`).
4. Дальше установщик гоняет сетевую установку: `go install`, `gem install`, `dotnet tool install`, `uv pip install` или `pip install`.
5. Здесь расходится: если шаг 4 падает (нет сети, ошибка registry, прокси) или пользователь жмёт Cancel, ветка ошибки ещё раз зовёт `remove_dir_all(&dir)` (`crates/ide-tools/src/lib.rs:1230-1232`, `:1300-1303`, `:1358-1361`, `:1490-1493`, `:1584-1587`). Установка падает, инструмента больше нет, языковой сервер, который работал минуту назад, не стартует.
6. У .NET есть ещё одна дыра: `dotnet_tool_version(...)?` (`crates/ide-tools/src/lib.rs:1332`) может упасть на сетевом запросе уже после удаления папки. Тогда очистка из шага 5 не выполняется, и на диске остаётся полусозданная папка с пустым `tool/`.

Для сравнения, `install_release` делает правильно: распаковывает в `.staging-<name>` и через `put_in_place` убирает старую папку в `.previous-<name>` только в самом конце, а если последний `rename` не удался, возвращает её на место (`crates/ide-tools/src/lib.rs:1723-1727`, `:1771-1776`, `:2093-2121`).

Где именно проблема: пять установщиков удаляют старую копию до того, как новая готова, хотя рядом уже есть безопасная схема со staging.

## Что меняем

- Ставим в `root/.staging-<name>` на той же файловой системе и в конце зовём существующий `put_in_place(staging, final_dir, previous, cancel)`. При ошибке удаляем только staging.
- Go: `GOBIN=<staging>/bin`.
- gem: `--install-dir <staging>/gems`. Обёртка `env_wrapper` сейчас пишет абсолютный путь к gems, поэтому пишем её после переноса или делаем путь относительным, как уже сделано в `cmd_path` для Windows.
- .NET: `dotnet tool install --tool-path <staging>/tool`; `dotnet_tool_version` зовём до создания каких-либо папок. Обёртка с `DOTNET_ROOT` и ссылка на exe тоже содержат абсолютный путь к `tool/`, их пишем после переноса.
- venv: venv зашивает абсолютный путь в скрипты `bin/*`, поэтому просто перенести его нельзя. Варианты: пересоздать venv на финальном месте после успешной установки во временный, или держать старый до успешной установки нового и только потом менять местами. Выбор — в design.
- pip-target: `--target` в staging, затем `put_in_place`.

## Не меняется

- Набор методов установки, их команды и источники пакетов.
- Формат манифеста инструмента и расположение финальных папок.
- `install_release`, `install_npm` и установка JDK.

## Критерий проверки

Юнит-тест с фальшивым `go` (и отдельно `gem`) в PATH, который выходит с кодом 1:

1. Заранее создаём `root/<tool>/bin/<exe>`.
2. Вызываем `install`.
3. Проверяем, что вызов вернул ошибку, а `<exe>` на месте.

На main тест должен падать. Пока не писали и не запускали.

## Открытые вопросы

- Как поступить с venv: пересоздавать на финальном месте или держать два venv рядом? Второе проще, но на время установки удваивает место на диске.
- Что делать, если старый языковой сервер ещё запущен и держит файлы (Windows)? У `put_in_place` для этого есть `retry_while_locked` и `before_replace`; применимость к этим методам не проверяли.

## Текст для GitHub issue

Title: Reinstalling a Go, gem, .NET tool, venv or pip-target tool deletes the working copy before the new one is ready

**Summary**

`install_go`, `install_gem`, `install_dotnet_tool`, `install_venv` and `install_pip_target` delete the tool's folder first and then run the network install. If the install fails or is cancelled, the previously working tool is gone. `install_release` already avoids this with a staging folder and `put_in_place`.

**Steps / mechanism**

1. A tool installed earlier works (for example `gopls`, `solargraph`, `csharp-ls`, a pip-venv language server).
2. The user clicks Install/Reinstall again, or a language-server version change triggers an install; `Tools::install_for_runtime` calls the method's installer.
3. The installer removes the existing folder: `install_go` removes `bin` (`crates/ide-tools/src/lib.rs:1223-1227`); `install_gem` (`:1284-1286`), `install_dotnet_tool` (`:1326-1330`), `install_venv` (`:1465-1468`) and `install_pip_target` (`:1575-1576`) remove the whole folder.
4. It runs `go install` / `gem install` / `dotnet tool install` / `uv pip install` / `pip install`.
5. On failure or cancel, the error path calls `remove_dir_all(&dir)` again (`:1230-1232`, `:1300-1303`, `:1358-1361`, `:1490-1493`, `:1584-1587`).
6. For .NET, `dotnet_tool_version(...)?` (`:1332`) can fail on a network lookup after the folder was deleted; the cleanup in step 5 is skipped and a half-created folder stays behind.

**Expected vs actual**

- Expected: a failed or cancelled reinstall leaves the previous working version in place.
- Actual: the tool is removed and its language server no longer starts until a reinstall succeeds.

**Proposed fix**

Install into `root/.staging-<name>` (same file system) and finish with the existing `put_in_place(staging, final_dir, previous, cancel)`; on failure delete only the staging folder. Go: `GOBIN=<staging>/bin`. gem: `--install-dir <staging>/gems`, and write the env wrapper after the move (it embeds an absolute path) or make it relative. .NET: resolve the version before creating any folders. venv: venvs embed their absolute path in `bin/*`, so either recreate the venv at the final path after a successful trial install, or keep the old venv until the new one succeeds and then swap.

**How to verify**

Unit test with a fake `go` (and `gem`) on PATH that exits 1: pre-create `root/<tool>/bin/<exe>`, call `install`, assert that it fails and `<exe>` still exists. Expected to fail on main. Found by code reading; the test has not been written or run yet.

## Решение

- Решение: берём с поправкой
- Приоритет: P1, сложность L
- Что поправить в proposal перед apply:
  - По .NET: обычная ошибка сетевой проверки версии превращается в `Ok(None)` (`lib.rs:1443–1452`). Ранний выход возможен при отмене, несовместимом или отсутствующем SDK.
  - Для переносимых установок использовать staging, проверку исполняемых файлов и манифеста до замены, `before_replace` перенести к моменту замены. Для venv ставить с корректным окончательным путём и восстанавливать старую версию при неудаче. Простого переименования staging недостаточно.
  - `put_in_place` восстанавливает старую папку только при ошибке `rename`. Ошибка создания обёртки или манифеста после замены требует отдельного отката.
  - Все пять установщиков удаляют прежние файлы до успешного завершения, кнопка Reinstall есть в `LanguageServersPage.tsx:456–463`.
- Порядок и зависимости: файлы `ide-tools/lib.rs`, `ide-tools/archive.rs`. После `review-run-minor-fixes` пункт 6 (общая часть `install_for_runtime`), параллельно нельзя. Вторая волна, после исправления конкуренции установок. Риск высокий.
- Не проверено: переносимость .NET, gem и venv на всех ОС.
