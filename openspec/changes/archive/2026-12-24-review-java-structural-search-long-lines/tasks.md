# Задачи

Сначала прочитайте `design.md` этой папки. Папка `openspec/` лежит в основном дереве `/Users/alex/GolandProjects/myopenidea`, в worktree её нет. Код правим только в worktree. Меняются `crates/ide-analysis/src/{lines,structural,duplicates}.rs`, `src/features/analysis/analysis.test.ts`, `src/features/analysis/replacePreview.test.tsx` и сгенерированный `src/bindings.ts`. Коммит делаете вы; push, PR и archive — координатор.

Доска — `/Users/alex/GolandProjects/myopenidea/.agents-$(date +%F).md`, писать только через `>>`. Тяжёлые прогоны (отмечены «под lock») — когда `heavy-build` свободен: дописать `lock`, после прогона `unlock`. Вывод тестов и замеры складывайте в `agent-log.md` этой папки, он пойдёт в PR.

## 1. Рабочее дерево

- [x] 1.1 Из основного дерева: `git fetch upstream`, затем `git worktree add --no-track -b fix/structural-search-long-lines .worktrees/structural-search-long-lines upstream/main`. Проверка: `git -C .worktrees/structural-search-long-lines branch --show-current` → `fix/structural-search-long-lines`.
- [x] 1.2 Строка `start` на доску: ветка и файлы. Проверка: `tail -1` доски → ваша строка.
- [x] 1.3 `pnpm install` в worktree. Проверка: `pnpm vitest run src/features/analysis` → зелёные.
- [x] 1.4 Убедиться, что `lineText` у `StructuralMatch` по-прежнему никто не читает. Проверка: `git grep -n lineText -- src/features/analysis` → только `analysis.test.ts` и `replacePreview.test.tsx`; `git grep -lw StructuralMatch` → только `crates/ide-analysis` и `src/bindings.ts`. Нашёлся другой читатель — остановиться и сообщить координатору.

## 2. Тест и замер до правки

- [x] 2.1 В `structural.rs` тест `cancelling_while_a_file_is_searched_drops_its_matches`: `load` вызывает `cancel.cancel()` и возвращает TypeScript с `log(1);`, образец `log($v$)`. Ждём: `on_file` не вызван, `matches == 0`, `cancelled == true`. Проверка (под lock): `cargo nextest run -p ide-analysis` → падает только он.
- [x] 2.2 В `structural.rs` охранный тест на лимит в одном файле: при трёх совпадениях и `max_matches: 3` `limit_hit == false`, при пяти — три совпадения и `limit_hit == true`. Проверка: та же команда → зелёный до и после.
- [x] 2.3 Временный `crates/ide-analysis/examples/long_lines.rs`, не коммитим. Только публичный API крейта, чтобы один файл собирался до и после правки. Режим и размер — аргументами:
  - `structural N`: одна строка JavaScript без переводов строк из N кусков примерно по 50 байт, в каждом ровно одно совпадение с `$A.length`. Язык `javascript`, `max_matches: 0`;
  - `structural-wide N`: то же, но в строковых литералах есть кириллица и эмодзи;
  - `duplicates N`: два однострочных файла, в каждом N функций не короче 60 токенов. В каждом выражении функции есть её номер, во втором файле функции идут в обратном порядке. `anonymize_identifiers: false`, `anonymize_literals: false`, `min_tokens: 60`;
  - `normal N`: структурный поиск по N обычным файлам на 500 коротких строк.

  Печатает время вызова (медиана из 5), число совпадений или групп и хэш всех `range`. Проверка: `cargo build --release -p ide-analysis --example long_lines` (под lock) → собирается.

- [x] 2.4 Замер до правки: `structural 2000`, `structural 4000`, `structural-wide 4000`, `duplicates 500`, `normal 500`. Для пиковой памяти каждый запуск через `/usr/bin/time -l`. Больше 4000 до правки не запускать: память растёт квадратично. Проверка: таблица в `agent-log.md` → время, `maximum resident set size`, число совпадений, хэш. От 2000 к 4000 время и память растут больше чем вдвое; если нет, остановиться и сообщить координатору.

## 3. Правка

- [x] 3.1 `lines.rs`: `Cow`, опорные точки, `line_start`, `line_text` убрать вместе с его проверкой в `utf16_columns_and_lines`. Тест: для текста с короткой первой строкой, `\r\n`, длинной второй строкой больше 5 КБ из ASCII, кириллицы и эмодзи сравнить `pos` с наивным подсчётом на каждой границе символа. Отдельно пустой текст и строка ровно в 1024 байта. Проверка: `cargo nextest run -p ide-analysis lines` → зелёные (после 3.2 и 3.3, раньше крейт не соберётся).
- [x] 3.2 `structural.rs`: убрать `line_text` из `StructuralMatch` и из теста `matches_ignore_formatting_and_respect_repeated_placeholders`, добавить `limit` и `cancel` в `search_text`. Помощник `matches` в тестах передаёт `usize::MAX` и новый токен. Проверка: `cargo nextest run -p ide-analysis structural` → зелёные, вместе с тестом 2.1.
- [x] 3.3 `duplicates.rs`: карта `Lines` вместо карты строк, `fragment` принимает `&Lines`. Проверка: `cargo nextest run -p ide-analysis duplicates` → зелёные, тесты не менялись.
- [x] 3.4 `pnpm gen:bindings` (под lock) и убрать `lineText` из данных двух тестов фронтенда. Проверка: `git diff --stat src/bindings.ts` → удалено только поле `lineText` с комментарием; `pnpm vitest run src/features/analysis` → зелёные.

## 4. Замер после правки

- [x] 4.1 Те же запуски, что в 2.4, плюс `structural 20000`. Проверка: таблица «до / после» в `agent-log.md` → число совпадений и хэши одинаковые; на `structural 4000` время и память меньше хотя бы в 5 раз; `normal 500` не медленнее 5 %.
- [x] 4.2 Решение по порогу. Не выполнен порог структурного поиска или `normal` — не коммитить, остановиться и отдать цифры координатору. Если `duplicates 500` ускорился меньше чем на 20 %, откатить `duplicates.rs` и `Cow` в `lines.rs`, остальное оставить. Проверка: запись в `agent-log.md` → решение и цифры.
- [x] 4.3 Удалить `crates/ide-analysis/examples/long_lines.rs`, текст сохранить в `agent-log.md`. Проверка: `git status --short` → только файлы из начала документа.

## 5. Проверки и коммит

- [x] 5.1 Проверка: `cargo fmt --all --check` → без вывода.
- [x] 5.2 Под lock, по одной. Проверка: `cargo clippy -p ide-analysis -p ide-host --all-targets -- -D warnings` → без предупреждений; `cargo nextest run -p ide-analysis` → зелёные; `cargo nextest run -p ide-host` → зелёные. Чужой упавший тест повторить отдельно и записать результат.
- [x] 5.3 Проверка: `pnpm typecheck`, `pnpm lint`, `pnpm format:check`, `pnpm knip`, каждая отдельно → без ошибок. e2e не нужны: интерфейс не меняется.
- [x] 5.4 Сверить `design.md` с тем, что вышло, расхождения записать в `agent-log.md`. Проверка: из основного дерева `openspec validate review-java-structural-search-long-lines --strict` → valid.
- [x] 5.5 Перед коммитом `git branch --show-current`, затем коммит `perf(analysis): keep structural search linear on very long lines`. Проверка: `git show --stat HEAD` → только файлы из начала документа; `git status --short` → пусто.
- [x] 5.6 Строка `done` на доску, lock снят. В отчёте: хэш коммита, diff по файлам, таблица замеров, отклонения. Проверка: `tail -1` доски → ваша строка.
