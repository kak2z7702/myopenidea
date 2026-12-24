# Не вызывать realpath на каждый файл в Compare with Branch

Тип — производительность. Находка статического ревью, severity medium. Путь кода подтверждён чтением, стоимость мы не измеряли.

## Проблема

1. Пользователь открывает Compare with Branch. Код в `crates/ide-vcs/src/compare.rs:167-173` собирает список файлов и для каждого проверяет, принадлежит ли он этому репозиторию (замыкание `contains`).
2. `contains` вызывается один раз на каждый неотслеживаемый файл из `git ls-files --others` (`compare.rs:176-182`) и дважды на каждый изменённый (новый и старый путь, `compare.rs:191-192`).
3. Внутри `contains` зовётся `self.at_root(&absolute)` (`crates/ide-vcs/src/roots.rs:~350`). Он сначала сравнивает корни на равенство (для пути файла это всегда промах), потом идёт в запасной путь: `dunce::canonicalize(root)` и `dunce::canonicalize(r.root())` для каждого репозитория. Итого 1 + R вызовов realpath на путь, где R — число репозиториев проекта.
4. Проблемный шаг. После `at_root` выполняется `or_else(|| self.for_path(&absolute))`. Лексический `innermost` обычно срабатывает, но если нет (проект через симлинк, `/var` против `/private/var`), `for_path` снова канонизирует путь и все корни.
5. Проект с 50 тысячами неотслеживаемых файлов (каталог сборки не в игноре) даёт больше 100 тысяч системных вызовов внутри одной отменяемой команды. Кеша результата в цикле нет.

Где именно проблема: проверка принадлежности файла репозиторию идёт через канонизацию путей на каждый файл, хотя ответ почти всегда один и тот же для целой папки.

## Что меняем

- Решаем принадлежность один раз на каталог (кеш по родительской папке) либо только лексически через `innermost`.
- `at_root` с канонизацией оставляем только для путей, которые сами являются каталогом с `.git`.
- Результат для каждого файла должен остаться тем же, в том числе для вложенных клонов и симлинков.

## Не меняется

- Состав списка файлов Compare, счётчики added/removed.
- Поведение для вложенных репозиториев: файлы вложенного клона не попадают в список внешнего.
- Публичные сигнатуры `at_root` и `for_path` (их используют другие места).

## Критерий проверки

- Тест на дереве с вложенным клоном и проектом, открытым через симлинк: список файлов до и после совпадает. Не писали.
- Подсчёт вызовов realpath (dtruss или strace) на проекте с большим неотслеживаемым деревом, до и после. Не измеряли.
- Существующие тесты compare проходят целиком.

## Открытые вопросы

- Достаточно ли лексической проверки для проектов за симлинками, или нужна одна канонизация корня на запрос? Не проверяли.
- Можно ли применить тот же кеш в соседних местах, где `at_root` зовут в цикле? Мы их не искали.

## Решение

- Решение: берём.
- Приоритет: P2, сложность S (оценка).
- Файлы: `crates/ide-vcs/src/compare.rs`, возможно `crates/ide-vcs/src/roots.rs`. Общих файлов с другими review-vcs change нет.

## Текст для GitHub issue

Title: Compare with Branch canonicalizes paths for every file (1 + R realpath calls each)

**Summary**

While building the file list, Compare with Branch decides per file whether it belongs to the current repository. That check falls back to `dunce::canonicalize` on the path and on every repository root, so the cost is about 1 + R realpath calls per path, and it is repeated for every untracked file. Found by static review; not measured.

**Mechanism**

1. `contains(rel)` in `crates/ide-vcs/src/compare.rs:167-173` is called once per untracked file (`compare.rs:176-182`) and twice per changed file (`compare.rs:191-192`).
2. It calls `at_root(&absolute)` (`crates/ide-vcs/src/roots.rs`, `at_root`): the equality check misses for a file path, then `dunce::canonicalize(root)` and `dunce::canonicalize(r.root())` run for every repository.
3. If `at_root` returns nothing, `for_path` runs: lexical `innermost` first, then canonicalization of the path and all roots when the lexical match fails (symlinked project, `/var` vs `/private/var`).
4. With 50k untracked files this is over 100k syscalls in one command, with no result cache.

**Expected vs actual**

- Expected: ownership is decided once per directory, or lexically.
- Actual (by code reading): repeated canonicalization per file.

**Proposed fix**

Cache the decision per parent directory, or use `innermost` only, and keep the canonicalizing `at_root` for paths that are directories containing `.git`.

**How to verify**

- Unit test with a nested clone and a symlinked project root: the resulting file list is unchanged.
- Count `realpath` calls with dtruss/strace on a large untracked tree before and after. Not measured.

## Сверка 2026-12-22

Сверяли с upstream/main 87f5a2882 чтением кода, ничего не запускали. Проблема на месте. Если этот раздел расходится с текстом выше, верен он.

- Код прежний: замыкание `contains` в `crates/ide-vcs/src/compare.rs` и `at_root` в `roots.rs:481-486`.
- Польза низкая: для каждого неотслеживаемого файла та же команда потом читает его целиком, чтобы посчитать строки (файлы до 10 МиБ), это сопоставимо по цене с парой `realpath`. Заметным вклад станет только при многих репозиториях в проекте: вызовов 1 + R на путь. Без замера не берём.
- Сначала `at_root` нужен для вложенного клона, чей корень сам попал в список, поэтому заменить его только на `for_path` нельзя.

## Итог

Дата: 2026-12-24. Код читали на upstream/main 0fa5739f7, ничего не собирали и не запускали.

Вердикт: не делаем.

Причина: для каждого такого файла та же команда читает его целиком, на этом фоне `realpath` не заметен. Замера, который показал бы обратное, нет.

Что осталось реальным, но не стоит PR:

- Лишние `realpath` на неотслеживаемый файл. Заметно станет при многих репозиториях в одном проекте.
