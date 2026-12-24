# Не удалять рабочую копию инструмента, пока новая не поставилась

Тип — устойчивость. Severity medium. Нашли статическим ревью по снимку main, ничего не запускали.

## Проблема

Установщики Go, gem, .NET tool, venv и pip-target первым делом удаляют папку инструмента и только потом ставят новую версию. Если установка падает, старой рабочей версии уже нет.

1. Пользователь раньше поставил инструмент, и он работает. Например, `gopls` через `go install`, `solargraph` через gem, `csharp-ls` через `dotnet tool`, Python-сервер в venv.
2. Пользователь жмёт Install или Reinstall ещё раз, или установку запускает смена версии языкового сервера. `Tools::install_for_runtime` вызывает установщик метода.
3. Установщик сразу удаляет папку инструмента:
   - `install_go` — папку `bin` (`crates/ide-tools/src/lib.rs:1291-1295`);
   - `install_gem` — всю папку (`crates/ide-tools/src/lib.rs:1353-1356`);
   - `install_dotnet_tool` — всю папку (`crates/ide-tools/src/lib.rs:1395-1398`);
   - `install_venv` — всю папку (`crates/ide-tools/src/lib.rs:1541-1543`);
   - `install_pip_target` — всю папку (`crates/ide-tools/src/lib.rs:1649-1652`).
4. Дальше установщик гоняет сетевую установку: `go install`, `gem install`, `dotnet tool install`, `uv pip install` или `pip install`.
5. Здесь расходится: если шаг 4 падает (нет сети, ошибка registry, прокси) или пользователь жмёт Cancel, ветка ошибки ещё раз зовёт `remove_dir_all(&dir)` (`crates/ide-tools/src/lib.rs:1298-1301`, `:1370-1373`, `:1434-1437`, `:1567-1570`, `:1658-1661`). Установка падает, инструмента больше нет, языковой сервер, который работал минуту назад, не стартует.
6. У .NET есть ещё одна дыра: `dotnet_tool_version(...)?` (`crates/ide-tools/src/lib.rs:1400`) может вернуть ошибку уже после удаления папки: нет SDK, SDK слишком старый или пользователь нажал Cancel (сетевая ошибка превращается в `Ok(None)` и сюда не ведёт). Тогда очистка из шага 5 не выполняется, и на диске остаётся полусозданная папка с пустым `tool/`.

Для сравнения, `install_release` делает правильно: распаковывает в `.staging-<name>` и через `put_in_place` убирает старую папку в `.previous-<name>` только в самом конце, а если последний `rename` не удался, возвращает её на место (`crates/ide-tools/src/lib.rs:1798-1802`, `:1864-1869`, `:2191-2219`).

Где именно проблема: пять установщиков удаляют старую копию до того, как новая готова, хотя рядом уже есть безопасная схема со staging.

## Что меняем

- На время установки отодвигаем старую папку в `.previous-<имя>` и ставим сразу на окончательное место. При ошибке и отмене возвращаем старую, при успехе убираем. Это касается пяти методов: Go, gem, .NET tool, venv и pip-target.
- Если IDE упала посередине, при следующем запуске возвращаем старую копию или убираем остаток.
- Один инструмент в общей папке данных ставит только один процесс.
- Поведение описываем в новой спеке `tool-installation`: раньше спека про это молчала.

Способ через staging, который предлагали сначала, не подходит: в venv и обёртках зашиты абсолютные пути. Подробности в `design.md`.

## Не меняется

- Набор методов установки, их команды и источники пакетов.
- Формат манифеста инструмента и расположение финальных папок.
- `install_npm` и установка JDK. В `install_release` меняется только фоновое удаление старой копии.

## Критерий проверки

Юнит-тест с фальшивым `go` (и отдельно `gem`) в PATH, который выходит с кодом 1:

1. Заранее создаём `root/<tool>/bin/<exe>`.
2. Вызываем `install`.
3. Проверяем, что вызов вернул ошибку, а `<exe>` на месте.

На main тест должен падать. Пока не писали и не запускали.

## Вне объёма

- npm, `pip --user`, gem в Ruby проекта, rustup и JDK: своей папки они не удаляют или уже безопасны.
- Параллельные установки разных npm-инструментов и докачка архивов (`review-run-minor-fixes`, пункты 4 и 6).

## Открытые вопросы

Нет, решения приняты в `design.md`. На Windows руками не проверяли, там полагаемся на CI.

## Сверка 2026-12-22

Живо, польза высокая. Сверяли по upstream/main 87f5a2882, не воспроизводили.

- Проверка обновлений знает только release и npm (`crates/ide-tools/src/lib.rs:1939-1952`), поэтому для `gopls`, `dlv`, `ruff`, `basedpyright`, `csharp-ls`, `debugpy`, `solargraph` кнопка Reinstall — единственный способ обновиться из IDE. Сбой сети или Cancel оставляет без языкового сервера или отладчика.
- Для release такую же проблему мейнтейнеры уже закрыли (#3228, тест `a_cancelled_install_leaves_the_previous_one_in_place` в `crates/ide-tools/src/tests.rs:1550`). Ожидаемое поведение известно, решения не нужно.
- Предлагаем способ проще staging: переименовать старую папку в `.previous-<name>`, ставить на окончательное место, при ошибке или Cancel вернуть старую, при успехе удалить. Абсолютные пути в venv, обёртках gem и .NET остаются верными, манифест лежит внутри папки и возвращается вместе с ней. Обёртка нужна одна, вокруг пяти методов в `install_for_runtime`, вместе с последней проверкой «установщик закончил, но программы нет» (`:1220`).
- Цена способа: на время установки инструмента нет на месте, как и сейчас. Если IDE упадёт посередине, `.previous-<name>` надо вернуть при следующей установке или запуске.
- На Windows переименование занятой папки падает, для этого рядом есть `retry_while_locked` и `before_replace`. На Windows не проверяли.
- Прежнюю зависимость от пункта 6 `review-run-minor-fixes` снимаем: установка и удаление одного инструмента уже исключают друг друга через `update_guard` (#10503).

Чем доказать: тест с фальшивым `go`, который выходит с кодом 1; такие же для gem, dotnet и venv. До правки старый файл исчезает.

## Текст для GitHub issue

Title: Reinstalling a Go, gem, .NET tool, venv or pip-target tool deletes the working copy before the new one is ready

**Summary**

`install_go`, `install_gem`, `install_dotnet_tool`, `install_venv` and `install_pip_target` delete the tool's folder first and then run the network install. If the install fails or is cancelled, the previously working tool is gone. `install_release` already avoids this with a staging folder and `put_in_place`.

**Steps / mechanism**

1. A tool installed earlier works (for example `gopls`, `solargraph`, `csharp-ls`, a pip-venv language server).
2. The user clicks Install/Reinstall again, or a language-server version change triggers an install; `Tools::install_for_runtime` calls the method's installer.
3. The installer removes the existing folder: `install_go` removes `bin` (`crates/ide-tools/src/lib.rs:1291-1295`); `install_gem` (`:1353-1356`), `install_dotnet_tool` (`:1395-1398`), `install_venv` (`:1541-1543`) and `install_pip_target` (`:1649-1652`) remove the whole folder.
4. It runs `go install` / `gem install` / `dotnet tool install` / `uv pip install` / `pip install`.
5. On failure or cancel, the error path calls `remove_dir_all(&dir)` again (`:1298-1301`, `:1370-1373`, `:1434-1437`, `:1567-1570`, `:1658-1661`).
6. For .NET, `dotnet_tool_version(...)?` (`:1400`) can fail (no SDK, SDK too old, cancelled) after the folder was deleted; the cleanup in step 5 is skipped and a half-created folder stays behind.

**Expected vs actual**

- Expected: a failed or cancelled reinstall leaves the previous working version in place.
- Actual: the tool is removed and its language server no longer starts until a reinstall succeeds.

**Proposed fix**

Move the installed folder aside to `.previous-<name>`, install at the final path, put the old folder back on failure or cancel, and remove it on success. Staging is not an option here: venvs and the gem/.NET wrappers embed absolute paths. An install interrupted by a crash is recovered at the next start; a per-tool file lock keeps a second process from touching a running install.

**How to verify**

Unit test with a fake `go` (and `gem`) on PATH that exits 1: pre-create `root/<tool>/bin/<exe>`, call `install`, assert that it fails and `<exe>` still exists. Expected to fail on main. Found by code reading; the test has not been written or run yet.

## Решение

Берём, способ «отодвинуть и вернуть» утвердил координатор 2026-12-22. Прежние замечания про staging и порядок после пункта 6 `review-run-minor-fixes` больше не действуют.
