# Закрытие одного вида файла стирает опечатки, синтаксические ошибки и предупреждения о путях во втором

Находка статического ревью `src/editor` (13a-2). Код читали, приложение не запускали.

Тип — фикс, спека молчала: спек на диагностики редактора нет.

## Проблема

1. Пользователь держит один файл в двух видах (две панели), например после Split. При пересборке вида через `syncContributions(true)` старые плагины тоже уничтожаются, но новые сразу ставят проверку в очередь, поэтому там диагностики возвращаются сами.
2. Плагины `spellingExtension`, `syntaxErrorsExtension` и `unresolvedReferences` (`src/editor/lsp/spelling.ts`, `syntaxErrors.ts`, `fileReferences.ts`) в каждом виде считают проверку сами. Результат каждый пишет в одну запись хранилища: путь файла плюс имя источника (`setFileDiagnostics(doc.path, PRODUCER, items)` в `src/editor/lsp/diagnostics.ts`). Бэкенд при этом работает дважды на каждую правку.
3. Пользователь закрывает одну панель, либо скрытая вкладка с этим же файлом вытесняется из восьми сохранённых видов (`KEPT_VIEWS` в `core/model/slot.ts`). Её плагин в `destroy` вызывает `setFileDiagnostics(doc.path, PRODUCER, [])` (`spelling.ts:330-339`, `syntaxErrors.ts:140-145`, `fileReferences.ts:189-194`).
4. Проблемный шаг: запись общая для обоих видов, поэтому очистка стирает и то, что показывает оставшийся вид. Подчёркивания, пункты в Problems и маркеры на полосе прокрутки пропадают.
5. Оставшийся плагин перезапускает проверку только на следующем `docChanged`. До первой правки пользователя диагностики не возвращаются.

Где именно проблема: `destroy` очищает запись, которой владеет не один вид, а файл целиком.

## Что меняем

- Одна общая функция `holdFileDiagnostics` рядом с `setFileDiagnostics` считает виды на пару путь и источник. Запись очищает последний из них.
- На неё переходят три плагина выше и `UnimplementedPlugin` (`semantic/cpp/unimplemented.ts`): у него та же ошибка, нашли при подготовке дизайна.

## Не меняется

- Сроки и задержки проверок, тексты сообщений, состав источников диагностик.
- Диагностики от языковых серверов и остальных источников.
- Публичный API `setFileDiagnostics`: сигнатура остаётся.

## Критерий проверки

- Тест на хранилище или на плагин: два вида одного файла, у одного вызываем `destroy`, у второго диагностики остаются.
- Вручную: файл с опечаткой в двух панелях, закрыть одну, во второй подчёркивание не пропадает. Не проверяли.

## Вне объёма

- Та же ошибка в `features/database/sqlSupport.ts`, `features/cucumber/index.ts`, `features/thymeleaf/index.ts`.
- Одна проверка на документ вместо проверки в каждом виде.

## Открытые вопросы

Нет. Сценарии с пересборкой, переносом вкладки и сменой языка разобраны в `design.md`.

## Решение

- Берём. Приоритет P2, сложность S (оценка).
- Зависимости: нет. Общие файлы: `src/editor/lsp/diagnostics.ts`, три плагина выше. Пересекается по файлам с `review-ea-minor-fixes` (пункт про устаревший ответ правит те же три плагина), делать лучше подряд.

## Сверка 2026-12-22

Сверяли с upstream/main 87f5a2882 чтением кода, ничего не запускали.

- Живой, польза средняя: файл в двух панелях — обычное дело, а подчёркивания и пункты Problems пропадают до следующей правки. Сложность S, риск низкий.
- Счётчик ключуем по пути и источнику. Последний вид по-прежнему очищает запись, иначе в Problems останутся данные закрытого файла.
- Доказательство: тест в `syntaxErrors.test.ts` и `spelling.test.ts` (вид уже создаётся в тестах настоящим `EditorView`), два вида одного пути, `destroy` у первого. Сейчас последняя публикация будет пустой.
- Среди PR в upstream такого исправления не нашли (`gh pr list`, поиск по словам про опечатки и разделённый редактор).

## Текст для GitHub issue

Title: Closing one view of a file clears typo, syntax-error and unresolved-reference diagnostics in the other view

Summary

When the same file is open in two editor views, closing one of them removes the Spelling, syntax-error and file-reference diagnostics from the view that stays open. They only come back after the next edit. Found by reading the code; not reproduced.

Mechanism

1. `lspExtensions()` (`src/editor/lsp/index.ts:81`) installs `spellingExtension`, `syntaxErrorsExtension` and `unresolvedReferences` into every view of a document.
2. Each plugin runs its own check and stores the result with `setFileDiagnostics(doc.path, PRODUCER, items)` (`src/editor/lsp/diagnostics.ts:~45`). The store is keyed by path and producer, so both views write to one entry.
3. When one view is destroyed, its plugin's `destroy` calls `setFileDiagnostics(doc.path, PRODUCER, [])` (`spelling.ts:330-339`, `syntaxErrors.ts:140-145`, `fileReferences.ts:189-194`).
4. The surviving view's plugin only re-checks on `docChanged`, so its diagnostics stay gone until the user types.

Expected vs actual

- Expected: the remaining view keeps showing typos, syntax errors and unresolved-path warnings.
- Actual: they disappear until the next edit.

Proposed fix

Clear the entry in `destroy` only when no other view of the same document still has the plugin (reference count per path and producer, or a check through `editorsFor(path)`).

How to verify

Open a file with a typo in two panes, close one pane, check the other. Add a unit test with two plugin instances on one path where one is destroyed. Not reproduced and not measured yet.
