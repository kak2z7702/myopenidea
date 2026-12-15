# Не пересылать весь notebook с выводами на каждое нажатие клавиши в ячейке

Тип — производительность (задержка при наборе). Severity по ревью — medium.

## Проблема

Нашли при статическом ревью снимка `main`. Путь по коду подтверждён, задержку при наборе не замеряли.

1. В notebook 30 графиков в выводах (base64 PNG, обычно по 0,5–2 МБ).
2. Пользователь вводит один символ в ячейке кода. CodeMirror сообщает `docChanged`, `CellEditor` вызывает `session.edit({ type: "setSource", … })` с полным текстом ячейки (`src/features/notebook/CellEditor.tsx:169-171`).
3. `session.edit` ставит правку в очередь, `pump()` отправляет `notebook_edit` (`src/features/notebook/session.ts:464-505`). Правки склеиваются, только пока предыдущая ещё в полёте.
4. Бэкенд применяет правку (`crates/ide-host/src/ops/notebook.rs:35-44`, `crates/ide-host/src/notebook.rs:233-240`) и вызывает `snapshot()`. Тот обходит дерево документа и строит новый `serde_json::Value` для каждого вывода, метаданных и вложений каждой ячейки (`crates/ide-notebook/src/document.rs:192-219`). Тот же снапшот получает наблюдатель через `changed`.
5. Полный снапшот (десятки мегабайт) сериализуется в JSON, идёт по IPC, разбирается в webview, `accept(result)` его публикует.
6. Здесь расходится: цена нажатия клавиши растёт с объёмом всех выводов в notebook, а не с размером правки. Обычный набор шлёт по полному снапшоту на каждый символ или два.

Где именно проблема: ответ на `setSource` — полный снапшот документа с выводами.

## Что меняем

Для `SetSource` возвращаем короткое подтверждение: новую `version`, `dirty`, `canUndo` и `canRedo`. Полные снапшоты оставляем для структурных правок, undo/redo и перезагрузки. Другие варианты, которые можно взять вместо или вместе:

- отдавать выводы только для ячеек, у которых они поменялись (ревизия на ячейку);
- debounce `setSource` в `CellEditor` на 150–300 мс.

## Не меняется

- Формат `.ipynb` на диске, undo/redo, обнаружение конфликтов по `version`.
- Что видит пользователь в ячейках и выводах.
- Наблюдатель `changed` (LSP-синхронизация ячеек) получает актуальные исходники.

## Критерий проверки

Сценарий `pnpm perf`: набор текста в notebook-фикстуре с крупными картинками в выводах, время кадров до и после. Либо Rust-бенч `NotebookService::edit` на таком документе. Не замеряли.

## Открытые вопросы

- Какой вариант берём: короткий ответ на `setSource`, ревизии на ячейку или debounce? Первый даёт больше всего, но меняет тип ответа команды и `src/bindings.ts`.
- Наблюдатель `changed` тоже получает полный снапшот. Что ему реально нужно (похоже, только исходники ячеек), мы не проверяли.

## Текст для GitHub issue

Title: Notebook: every keystroke in a cell rebuilds and sends the whole notebook, including all outputs

**Summary**

Each `setSource` edit returns a full `NotebookSnapshot`, which converts every cell's outputs, metadata and attachments into fresh `serde_json::Value`s, serialises them over IPC and parses them in the webview. With large image outputs, the cost of one keystroke grows with the size of all outputs. Code path confirmed by static review; typing lag not measured.

**Mechanism**

1. A notebook has 30 base64 PNG outputs (0.5–2 MB each).
2. Typing one character: `CellEditor` calls `session.edit({type: "setSource", …})` on every doc change (`src/features/notebook/CellEditor.tsx:169-171`).
3. `pump()` sends `notebook_edit` (`src/features/notebook/session.ts:464-505`); edits are coalesced only while another one is in flight.
4. The backend applies the edit and builds `snapshot()` (`crates/ide-host/src/ops/notebook.rs:35-44`, `crates/ide-host/src/notebook.rs:233-240`), which walks every cell and converts outputs/metadata/attachments with `Node::value` (`crates/ide-notebook/src/document.rs:192-219`).
5. The full snapshot (tens of MB) is serialised, sent over IPC, parsed and published by `accept(result)`.

**Expected vs actual**

- Expected: a keystroke costs roughly the size of the edit.
- Actual: a keystroke costs roughly the size of all outputs in the notebook.

**Proposed fix**

Return a small acknowledgement for `SetSource` (`version`, `dirty`, `canUndo`, `canRedo`) and keep full snapshots for structural edits, undo/redo and reloads. Alternatives: per-cell output revisions so only changed outputs are sent; debounce `setSource` in `CellEditor` (150–300 ms).

**How to verify**

A `pnpm perf` scenario typing into a notebook fixture with large image outputs (frame times before/after), or a Rust bench of `NotebookService::edit` on such a document. Not measured.

## Решение

- Решение: берём с поправкой
- Приоритет: P1, сложность M
- Что поправить в proposal перед apply:
  - Открытый вопрос proposal закрыт: `NotebookLspObserver::changed` (`project.rs:3870`) использует только тип ячейки, ID и исходник, построение outputs для LSP избыточно.
  - Делаем компактное подтверждение `SetSource` и облегчённое уведомление наблюдателю, убираем саму материализацию полного снимка на Rust-стороне. Простой debounce проблему устраняет лишь частично.
  - Сохранить `authoritativeVersion`, объединение с более свежими выводами Channel (`session.ts:271–304`), восстановление `outOfSync` и синхронизацию DocId. Отдельно обработать случай, когда версия продвинулась из-за выполнения ячейки.
  - В `session.ts` не добавлять прямых импортов других frontend-фич (`review-feat-a-cross-feature-imports`).
  - После изменения IPC-типов регенерировать `src/bindings.ts`. Риск средний.
- Порядок и зависимости: после начала работ по `review-data-notebook-output-limit-kills-kernel` согласовать семантику версий и обрезки; Rust-части параллельно, обработку событий в `session.ts` проверять вместе. Общий `project.rs` с `review-lsp-keystroke-doc-copy` (там `DocumentObserver::changed`) и `review-editor-search-registry-lock`, `review-editor-watcher-self-join`, `review-editor-save-blocks-all-edits`, `review-editor-minor-fixes`: прямого конфликта по функциям нет.
- Не проверено: задержки набора.
