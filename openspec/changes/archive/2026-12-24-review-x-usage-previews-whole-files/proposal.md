# Список использований тянет через IPC целые файлы ради одной строки

Тип — производительность. Находка статического ревью снимка main (отчёт 12-4). Мы ничего не собирали, не запускали и не замеряли, размер ответа ниже посчитан на бумаге.

## Проблема

1. Пользователь запускает Find Usages, Go to Implementation или открывает список целей перехода. Фронтенд получает от языкового сервера список мест в N файлах. По комментарию в коде, в списке использований их могут быть тысячи (`src/editor/lsp/files.ts:27-29`).
2. Чтобы показать превью строки у каждого места, фронтенд вызывает `readManyFileLines(paths)` (`src/editor/lsp/files.ts:31-65`). Файлы, которые не открыты в редакторе, он одним вызовом запрашивает у бэкенда через `fs_read_texts`.
3. Бэкенд (`crates/ide-host/src/ops/fs.rs:537-558`) читает каждый файл целиком в несколько потоков и возвращает `Vec<Option<String>>` с полным текстом всех файлов.
4. Весь ответ сериализуется в JSON, проходит через IPC и разбирается в webview. Затем фронтенд на UI-потоке режет каждый файл на строки регуляркой `text.split(/\r\n?|\n/)` (`files.ts:47-51`).
5. Здесь расходится объём с потребностью: для списка использований и списка целей нужна одна строка на место. `groupUsages` берёт `files.get(l.path)?.[l.range.start.line]` (`src/features/code-insight/usages.ts:69`), так же поступают `locationItems` (`src/editor/lsp/navigation.ts:350-352`), `overriddenReferences` (`src/editor/lsp/overriddenReferences.ts:63-65`) и проверка Make Static (`src/features/analysis/makeStatic.ts:59,81`). На 2 000 файлов по 30 КБ это порядка 60 МБ JSON и 2 000 полных разбиений ради 2 000 коротких строк. Цифра расчётная, не замеряли.

Где именно проблема: `fs_read_texts` отдаёт файлы целиком, хотя самые массовые вызывающие (список использований) читают из каждого файла одну-две строки.

Уточнение к отчёту ревью: не все вызывающие обходятся одной строкой. Гаттеры реализаций и лямбд ищут объемлющий тип по тексту выше места (`enclosingTypeName`, `src/editor/navigation/lineMarkers.ts:376`; вызовы в `lambdaGutter.ts:208-216` и `implementationGutter.ts:453`), граф наследования разбирает импорты файла (`src/editor/navigation/inheritanceGraph.ts:191,258`). Им нужен файл целиком или хотя бы его начало, их эта правка не трогает.

## Что меняем

- Добавляем команду бэкенда, которая принимает пары «путь и номера строк» и возвращает только эти строки. Текст берём так же, как `fs_read_texts`: сначала несохранённый буфер через `Project::text_of`, иначе файл с диска.
- Список использований (`usages.ts`: пути на строках 288, 364, 515), `locationItems`, `overriddenReferences` и Make Static переводим на новую команду. Для них на фронтенде появляется функция вида `readLinesAt(locations)`.
- `readManyFileLines` и `fs_read_texts` остаются для тех, кому нужен файл целиком: гаттеры, граф наследования, `src/features/http-client/spring/routeIndex.ts`, `src/features/settings/pages/RunTargetsBody.tsx`.

## Не меняется

- Что видит пользователь: те же строки превью, подписи и группы в списке использований, те же метки в списке целей.
- Приоритет открытого редактора: для открытого файла текст берём из редактора, с несохранёнными правками.
- Кэш строк между частичными результатами поиска (`fromDisk` в `usages.ts:292-310`) работает как раньше, просто хранит меньше.

## Вне объёма

- `locationItems` в `src/editor/lsp/navigation.ts`, гаттеры и граф наследования: им нужен текст выше места.
- Диапазон строк вместо номера строки в новой команде.
- Кэш строк между разными поисками.

## Критерий проверки

- Тест бэкенда для новой команды: файл с `\r\n`, файл с несохранённым буфером, несуществующий файл, номер строки за концом файла.
- Тест фронтенда: `groupUsages` на одном и том же наборе мест даёт одинаковый результат при чтении целых файлов и при чтении только нужных строк.
- Замер: Find Usages по символу, который встречается примерно в 1 000 файлов фикстуры (например, общий утилитный класс в Java-проекте), до и после: размер ответа IPC и время до первого рендера списка, на одной машине. Если подходящей фикстуры нет, сгенерируем. Пока не измеряли.

## Открытые вопросы

- Насколько это заметно на типичном проекте, мы не проверяли. На маленьких списках выигрыша не будет, правка нужна для больших.
- Колонки и подписи в списке использований (`endCol`, `kind`) зависят только от строки начала места. Если в будущем превью станет многострочным, новой команде понадобится диапазон, а не номер строки. Делать ли диапазон сразу?
- Нужен ли гаттерам частичный текст (например, только строки выше места), мы не разбирали. Это отдельная правка.

## Текст для GitHub issue

Title: Usage lists read whole files over IPC to show one preview line per location

**Summary**

Find Usages, goto-target choosers and a few other features build their line previews with `readManyFileLines`, which fetches the full text of every file through `fs_read_texts`, sends it to the webview as JSON and splits every file into lines on the UI thread. These callers then read a single line per location. For large usage lists this means a very large IPC payload and a lot of UI-thread work for a few short strings. Found by static review; not reproduced or measured.

**Mechanism**

1. The language server returns locations in N files (the code comment says usage lists "can name thousands", `src/editor/lsp/files.ts:27-29`).
2. `readManyFileLines` (`src/editor/lsp/files.ts:31-65`) requests every file not open in an editor with one `fs_read_texts` call.
3. `fs_read_texts` (`crates/ide-host/src/ops/fs.rs:537-558`) returns the complete contents of every file as `Vec<Option<String>>`.
4. The payload is serialized to JSON, crosses IPC, is parsed by the webview, and each file is split with `text.split(/\r\n?|\n/)` on the UI thread (`files.ts:47-51`).
5. The callers then read one line per location: `groupUsages` (`src/features/code-insight/usages.ts:69`), `locationItems` (`src/editor/lsp/navigation.ts:350-352`), `overriddenReferences` (`src/editor/lsp/overriddenReferences.ts:63-65`), Make Static (`src/features/analysis/makeStatic.ts:59,81`). Back-of-the-envelope: 2,000 files of 30 KB is about 60 MB of JSON for 2,000 short lines (estimate, not measured).

Note: some callers genuinely need more than one line and are out of scope here: the implementation and lambda gutters look up the enclosing type (`src/editor/navigation/lineMarkers.ts:376`, `implementationGutter.ts:453`, `lambdaGutter.ts:208-216`) and the inheritance graph parses imports (`inheritanceGraph.ts:191,258`).

**Expected vs actual**

- Expected: the payload is proportional to the number of locations.
- Actual: the payload is proportional to the total size of all files that contain a location.

**Proposed fix**

- Add a backend command that takes `(path, lines[])` pairs and returns only those lines, still preferring the unsaved buffer via `Project::text_of`.
- Move the one-line callers listed above to it.
- Keep `fs_read_texts` / `readManyFileLines` for callers that need whole files (gutters, inheritance graph, `src/features/http-client/spring/routeIndex.ts`, `src/features/settings/pages/RunTargetsBody.tsx`).

**How to verify**

- Backend test for the new command: CRLF file, unsaved buffer, missing file, line past EOF.
- Frontend test: `groupUsages` produces identical groups from whole-file lines and from the new per-line result.
- Measurement: Find Usages on a symbol used in ~1,000 files of a fixture project, before/after, same machine: IPC payload size and time to first render of the list. Not measured yet.

## Решение

- Решение: берём с поправкой
- Приоритет: P1, сложность M
- Что поправить в proposal перед apply: ошибка proposal: navigation.ts:362 вызывает enclosingType, который в lineMarkers.ts:303-313 просматривает до 2000 предыдущих строк; перевод locationItems на одну строку сломает подписи и различение одноимённых реализаций. Для этого пути, гаттеров и графа наследования оставить прежнее чтение, navigation.ts пока не трогать. Кэшировать по паре «путь, номер строки», догружать новые строки при частичных результатах, повторять неудачные чтения; сохранить виртуальные документы, приоритет изменённого редактора, пустую последнюю строку и консервативное поведение Make Static без текста. Новая команда через #[command(trust = ...)] и domain! в ide-host, IdeResult, строки с нуля, колонки UTF-16, bindings только генератором; для длительного чтения предусмотреть отмену. Оценку 60 МБ считать условной.
- Порядок и зависимости: независим от остальных реализаций группы, можно параллельно с review-debug-profile-collect-cancel; общий src/bindings.ts перегенерировать после слияния, не править руками. Общий ide-host/src/ops/fs.rs с review-core-fs-create-file-main-thread и review-core-sync-commands-main-thread: функции разные, согласовать список domain!. Измерять совместно с review-lsp-* Find Usages.
- Не проверено: выигрыш IPC, задержка, работа удалённого хоста.

## Сверка 2026-12-22

Сверяли с upstream/main 87f5a2882 чтением кода, ничего не запускали. Проблема на месте. Если этот раздел расходится с текстом выше, верен он.

- Проблема в main осталась: `usages.ts:300,313,378,535`, `overriddenReferences.ts:63`, `makeStatic.ts:81` читают файлы целиком. Строки библиотечных классов сервер иногда присылает сам (`ClassifiedReference.text`), их не читаем.
- Ветка `fix/review-usage-previews` (b20c1249c) отстаёт от upstream/main на 415 коммитов. `git merge-tree` конфликтов не показал. `src/bindings.ts` и `commands.snap` всё равно перегенерировать.
- Дефект ветки, исправить до PR: в `readLines` (`usages.ts`) для файла, который уже читали с диска, берутся строки из `fromDisk`, даже если `readLinesAt` вернул текст из редактора. Если пользователь открыл файл между частичными результатами, а в нём нашлись новые места, их превью останется пустым. В main такого нет. Нужен тест.
- Второй недочёт: если команды нет на старом сервере (P2P), `readLinesAt` читает каждый файл отдельным вызовом без ограничения параллельности. Запасной путь должен идти через `readManyFileLines`.
- Третий: номер запроса `nextRequestId()` никому не отдаётся, поэтому отменить чтение вместе с поиском нельзя. Либо передаём `request` поиска отдельным каналом, либо убираем отмену.
- Замера «до и после» нет, а для PR о производительности CONTRIBUTING его требует. Без него PR не открываем.
