# Дизайн: отмена Pull Members Up и Push Members Down

Код читали на upstream/main b9f1e0550, ничего не запускали. Номера строк могут съехать, ищите по именам функций. Пути ниже — от корня worktree.

## Что есть сейчас

- `src/editor/refactor/HierarchyDialog.tsx`, `HierarchyDialogInner`: `close()` очищает `useHierarchyDialog.request`, `submit()` ждёт `refactorHierarchy(...)` и только потом сверяет `request`. Сигнала отмены нет.
- `src/editor/refactor/hierarchy.ts`, `refactorHierarchy`: запрос `lspHierarchyRefactor` с id прямо из `nextRequestId()`, дальше `confirmConflicts`, превью через `openPopup` или локальная `applyEdit(view, edit)`.
- Образец рядом: `src/editor/refactor/ChangeSignatureDialog.tsx` (`running`, `useEffect`, `close`, `submit`) и `src/editor/refactor/signature.ts` (`changeSignature`, экспортируемые `cancellable` и `applyEdit`). `extractInterface.ts` уже берёт эти функции из `./signature`, делаем так же.

## Решения

1. `refactorHierarchy` получает пятый, необязательный параметр `signal?: AbortSignal`. Существующие вызовы в тестах остаются верными.
2. Запрос идёт через `cancellable(signal, (id, wanted) => lspRequest(() => commands.lspHierarchyRefactor(id, ...), wanted))`. Аргументы команды после id не меняются.
3. Локальную `applyEdit` в `hierarchy.ts` удаляем, берём из `./signature`: она проверяет сигнал после `whenAllSynced`. Неиспользуемые импорты убираем (`whenAllSynced`, `reportLspError`, возможно тип `WorkspaceEdit`). `nextRequestId` остаётся, он нужен `startHierarchyRefactoring`.
4. В диалоге `running = useRef<AbortController | null>(null)`. `submit` создаёт новый контроллер, `close` и размонтирование его гасят. Как в `ChangeSignatureDialog.tsx`.
5. `confirmConflicts` не трогаем, хотя `confirmProblems` в `signature.ts` такая же: объединение к багу не относится.

## Отмена по этапам

| Когда пришла отмена                        | Что должно быть                                       | Чем обеспечено                                                                         |
| ------------------------------------------ | ----------------------------------------------------- | -------------------------------------------------------------------------------------- |
| ждём `whenSynced(view)` до запроса         | запрос не уходит                                      | `cancellable` бросает `cancelled` при погашенном сигнале                               |
| `lspRequest` ждёт синхронизации редакторов | запрос не уходит                                      | `wanted`                                                                               |
| запрос у сервера                           | уходит `cancelRequest(id)`, поздний ответ отбрасываем | слушатель в `cancellable` и проверка `signal?.aborted` сразу после ответа              |
| сервер ответил ошибкой после отмены        | ничего не показываем                                  | в `catch`: `isCancelled(e) \|\| signal?.aborted` даёт `{ status: "stay" }` без `error` |
| открыт «Problems Detected»                 | после ответа ни правки, ни превью                     | проверка `signal?.aborted` после `confirmConflicts`                                    |
| `applyEdit` ждёт `whenAllSynced`           | правка не уходит                                      | проверка внутри общей `applyEdit`                                                      |
| `applyWorkspaceEdit` уже отправлена        | правка идёт до конца                                  | ничего не отменяем, см. ниже                                                           |

### Отмена во время применения

`applyWorkspaceEdit` — одна команда с правкой целиком. На бэкенде она выполняется одним блокирующим вызовом (`apply_workspace_edit` в `crates/ide-host/src/ops/lsp.rs`), id запроса у неё нет, и отменить её нельзя. Поэтому граница такая: до отправки команды отмена действует, после отправки закрывается только диалог. `cancelRequest` на этом этапе не шлём и новых проверок после отправки не добавляем: они не вернут файлы назад. Что делает бэкенд, если часть файлов не записалась, этот change не меняет.

`refactorHierarchy` в этом случае возвращает `done`. Диалог уже закрыт, `submit` выходит по проверке `getState().request !== request`.

## Инварианты

- `onConfirm` превью зовёт `applyEdit(view, edit)` без сигнала. После открытия превью диалог закрывается через `close()`, а она гасит контроллер. Если передать сигнал, «Do Refactor» молча ничего не сделает.
- Между последней проверкой сигнала и `openPopup` нет `await`.
- Cancel в «Problems Detected» оставляет диалог открытым, как сейчас. Новый Refactor создаёт новый контроллер.
- Проверку `getState().request !== request` в `submit` оставляем: она не даёт менять состояние закрытого диалога.
- Тексты и вид диалога не меняются, новых строк для перевода нет.

## Другие пути той же операции

- `startHierarchyRefactoring` (открытие диалога) уже отбрасывает ответ отменённого запуска. Повторный запуск во время `whenSynced` шлёт лишний запрос, но файлы не меняет; решили не трогать (`review-eb-minor-fixes`, пункт 1).
- Превью отменяется своей кнопкой и до «Do Refactor» ничего не применяет.
- Change Signature, Extract Interface и Move для Python сигнал уже передают. Остальные рефакторинги не проверяли.

## Не трогать

`signature.ts`, соседние диалоги, `src/bindings.ts`, Rust, `java/`, тексты.

## Чем доказываем

- Юнит-тесты в `hierarchy.test.ts` на этапы из таблицы.
- e2e в `e2e/hierarchyRefactor.spec.ts`: настоящий диалог, ответ сервера задержан, Cancel. Он проверяет и связку диалога с сигналом, которую юнит не видит.
- Проверка в приложении не нужна: вид не меняется, сервер в e2e подменён на границе IPC. На настоящем jdtls не проверяем, это пишем в PR прямо.

## Риски

- Передать сигнал в `onConfirm` превью по аналогии с соседней веткой. Ловит существующий тест превью, дополненный `abort()` перед `onConfirm`.
