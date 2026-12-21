# Закрытие одного вида файла стирает опечатки, синтаксические ошибки и предупреждения о путях во втором

Находка статического ревью `src/editor` (13a-2). Код читали, приложение не запускали.

## Проблема

1. Пользователь держит один файл в двух видах (две панели), либо вид пересобирается через `syncContributions(true)`: каждый вызов `lspExtensions()` создаёт новые `ViewPlugin`, старые уничтожаются.
2. Плагины `spellingExtension`, `syntaxErrorsExtension` и `unresolvedReferences` (`src/editor/lsp/spelling.ts`, `syntaxErrors.ts`, `fileReferences.ts`) в каждом виде считают проверку сами. Результат каждый пишет в одну запись хранилища: путь файла плюс имя источника (`setFileDiagnostics(doc.path, PRODUCER, items)` в `src/editor/lsp/diagnostics.ts`). Бэкенд при этом работает дважды на каждую правку.
3. Пользователь закрывает одну панель. Её плагин в `destroy` вызывает `setFileDiagnostics(doc.path, PRODUCER, [])` (`spelling.ts:322-327`, `syntaxErrors.ts:140-146`, `fileReferences.ts:188-195`).
4. Проблемный шаг: запись общая для обоих видов, поэтому очистка стирает и то, что показывает оставшийся вид. Подчёркивания, пункты в Problems и маркеры на полосе прокрутки пропадают.
5. Оставшийся плагин перезапускает проверку только на следующем `docChanged`. До первой правки пользователя диагностики не возвращаются.

Где именно проблема: `destroy` очищает запись, которой владеет не один вид, а файл целиком.

## Что меняем

- В `destroy` трёх плагинов очищаем запись только когда у файла не осталось другого вида с тем же плагином. Простой способ: счётчик на пару путь и источник рядом с `setFileDiagnostics`, либо проверка по `editorsFor(path)`.
- Если счётчик в хранилище окажется шире, чем нужно, запасной вариант: оставшийся плагин сам перезапускает проверку, когда уничтожается соседний.
- Считать проверку один раз на документ, а не на вид, не берём в этот change: это отдельная перестройка.

## Не меняется

- Сроки и задержки проверок, тексты сообщений, состав источников диагностик.
- Диагностики от языковых серверов и остальных источников.
- Публичный API `setFileDiagnostics`: сигнатура остаётся.

## Критерий проверки

- Тест на хранилище или на плагин: два вида одного файла, у одного вызываем `destroy`, у второго диагностики остаются.
- Вручную: файл с опечаткой в двух панелях, закрыть одну, во второй подчёркивание не пропадает. Не проверяли.

## Открытые вопросы

- Все ли способы получить второй вид (сплит, отрыв вкладки, пересборка через `syncContributions(true)`) заканчиваются вызовом `destroy`: не проверяли.
- Сколько видов одного файла бывает на практике: не измеряли.

## Решение

- Берём. Приоритет P2, сложность S (оценка).
- Зависимости: нет. Общие файлы: `src/editor/lsp/diagnostics.ts`, три плагина выше. Пересекается по файлам с `review-ea-minor-fixes` (пункт про устаревший ответ правит те же три плагина), делать лучше подряд.

## Текст для GitHub issue

Title: Closing one view of a file clears typo, syntax-error and unresolved-reference diagnostics in the other view

Summary

When the same file is open in two editor views, closing one of them removes the Spelling, syntax-error and file-reference diagnostics from the view that stays open. They only come back after the next edit. Found by reading the code; not reproduced.

Mechanism

1. `lspExtensions()` (`src/editor/lsp/index.ts:75`) installs `spellingExtension`, `syntaxErrorsExtension` and `unresolvedReferences` into every view of a document.
2. Each plugin runs its own check and stores the result with `setFileDiagnostics(doc.path, PRODUCER, items)` (`src/editor/lsp/diagnostics.ts:~45`). The store is keyed by path and producer, so both views write to one entry.
3. When one view is destroyed, its plugin's `destroy` calls `setFileDiagnostics(doc.path, PRODUCER, [])` (`spelling.ts:322-327`, `syntaxErrors.ts:140-146`, `fileReferences.ts:188-195`).
4. The surviving view's plugin only re-checks on `docChanged`, so its diagnostics stay gone until the user types.

Expected vs actual

- Expected: the remaining view keeps showing typos, syntax errors and unresolved-path warnings.
- Actual: they disappear until the next edit.

Proposed fix

Clear the entry in `destroy` only when no other view of the same document still has the plugin (reference count per path and producer, or a check through `editorsFor(path)`).

How to verify

Open a file with a typo in two panes, close one pane, check the other. Add a unit test with two plugin instances on one path where one is destroyed. Not reproduced and not measured yet.
