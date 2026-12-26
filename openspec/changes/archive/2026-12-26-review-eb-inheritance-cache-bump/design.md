# Сохранённый документ не спрашивает маркеры наследования заново

Проблема и числа замера описаны в `proposal.md`. Здесь точное условие, разбор случаев, в которых маркеры могли бы устареть, и черновик PR. Код сверен с upstream/main 772d08c8d.

## Условие

Событие `fsChanged` считаем сохранением документа A, если выполнено всё:

- в `created` и `modified` вместе ровно один путь, и это путь A;
- `removed` пуст;
- A не файл Python (`.py`, `.pyi`).

Тогда общий счётчик `changes` растёт как обычно, но запись A в `docMarkers` получает новое значение счётчика, если до события она была действительной. В остальных случаях всё работает как сейчас: ответы сбрасываются у всех документов.

`created` и `modified` не различаем: на macOS сохранение недавно созданного или атомарно заменённого файла приходит как `created`. Настоящий новый файл записи в кеше не имеет, поэтому сохранять для него нечего, а остальные документы свои ответы сбросят.

Проход по `fsChanged` запускаем только там, где ответы устарели. Проверка одна на маркеры и линзу: запись есть, её `Text` совпадает с текстом редактора, её `changes` равен общему счётчику.

## Правка

- `src/editor/navigation/implementationGutter.ts`:
  - `onlyWritten(e)` возвращает единственный записанный путь или `null`;
  - `viewStale(view)` говорит, устарели ли ответы для документа редактора; на неё же переходит проверка при получении фокуса;
  - обработчик `fsChanged` в `watchChanges` переносит счётчик для записи A и обновляет только устаревшие редакторы.
- `src/editor/lsp/implementationLens.ts`: обработчик `fsChanged` проверяет `viewStale`. К этому моменту счётчик уже перенесён: линза вызывает `watchChanges()` раньше, чем подписывается сама, а обработчики идут в порядке подписки. Порядок держим тестом линзы.
- `src/editor/navigation/recursionGutter.ts` и `lspMarkerGutter.ts`: если `onlyWritten(e) === ctx.path`, `watchOtherFiles` не сбрасывает `memo`, а только перезапускает проход (`retry`). Этим же пользуются маркеры лямбд. Обе функции работают только для Java, Python их не касается.
- `isPythonFile` в `inheritanceGraph.ts` и `EventOf` в `platform/ipc.ts` становятся экспортируемыми.

Очередь `fillShared` из прототипа сюда не входит, это `review-eb-implementation-requests-twice`.

## Что изменили против прототипа и proposal

В proposal и прототипе условие другое: все записанные файлы открыты в редакторах. Мы прогнали прототип и новый вариант на поддельных ответах сервера и нашли три места.

1. Python. После правки класса граф наследования остаётся старым: проход маркеров берёт его из кеша, а правленые классы попадают туда только по `fsChanged` о сохранении. Проход после сохранения здесь не лишний, он и рисует маркер. С прототипом маркер у класса, к которому в этом же файле дописали наследника, после сохранения не появлялся вообще. Поэтому Python исключаем. Обновлять граф сразу после правки было бы правильнее, но это другая задача.
2. Два файла в одном событии. Поправили A, потом B, сохранили оба. Прототип оставлял ответы B, хотя для B файл A чужой. Если сервер узнаёт о правке A только после сохранения, маркеры B остаются старыми. По этой же причине в proposal отказались от первого варианта. С одним путём такого нет, а когда сохраняют сразу несколько файлов, запросов столько же, сколько сейчас.
3. Уход на другую вкладку. Автосохранение срабатывает, когда редактор уже снят, `editorsFor` его не находит, и прототип сбрасывал ответы. При возврате на вкладку всё спрашивалось заново. Проверка на открытый редактор не нужна: ответы привязаны к объекту `Text`, и для другого текста они не подойдут.

Условие при этом стало проще: не нужно обходить пути и искать редакторы.

## Что с документом B, когда сохранён A

1. IDE пишет A на диск, примерно через 100 мс наблюдатель присылает `fsChanged` с путём A.
2. `watchChanges` увеличивает счётчик и переносит его в запись A. Запись B остаётся со старым значением.
3. Плагины B видят, что ответы устарели, и через 500 мс спрашивают всё заново, как сейчас. В A могла появиться реализация интерфейса из B.

Проход B дорогой, если B большой, но его мы оставляем: дёшево узнать, задела ли правка A объявления типов, нельзя.

## Что с идущим проходом

1. Пользователь правит A, через 500 мс начинается проход. Он пишет ответы в запись A.
2. Посреди прохода приходит `fsChanged` о сохранении. Счётчик переносится в ту же запись, объект не меняется.
3. `viewStale` для A возвращает `false`, поэтому проход не перезапускается и дописывает ответы туда же.

Если сохранение пришло раньше, чем проход начался, запись A ещё старая. Плагин заново отсчитает 500 мс, и проход будет один.

## Почему внешнее изменение открытого файла не потеряется

По самому `fsChanged` нельзя отличить своё сохранение от чужой записи. Это и не нужно: чужая запись меняет текст документа, а новый текст сбрасывает ответы.

Файл без несохранённых правок, его меняет `git checkout` или агент:

1. Наблюдатель в бэкенде отправляет `fsChanged`, и только потом вызывает обработчик проекта (`Watcher::start_with` в `ide-vfs`, `Watcher::start` в `ide-host/src/project.rs`).
2. Фронтенд получает `fsChanged` с путём A. Ответы A остаются: в редакторе пока старый текст, и они ему соответствуют.
3. Обработчик проекта обновляет индекс и вызывает `documents.on_disk_changed`. Тот перечитывает A и отправляет `docPatched`.
4. Фронтенд применяет правку. `MarkersPlugin.update` видит `docChanged`, увеличивает счётчик, отменяет текущий проход и ставит новый. Линза делает то же самое.
5. Новый проход идёт по новому объекту `Text`, старая запись для него не подходит.

Между шагами 2 и 4 на экране старые маркеры у старого текста, как и сейчас. Если `git checkout` поменял несколько файлов, событие содержит несколько путей, и ответы сбрасываются у всех ещё на шаге 2.

Обратный порядок тоже возможен: при возврате фокуса в окно IDE сама сверяет открытые файлы с диском, и `docPatched` приходит раньше `fsChanged`. Тогда правка уже сбросила ответы, а `fsChanged` относится к тому же тексту. Проход по нему не перезапускается.

Файл с несохранёнными правками, который изменили снаружи:

1. Приходит `fsChanged` с путём A, ответы A остаются.
2. `on_disk_changed` видит, что в буфере есть правки, текст не трогает и отправляет `docDiskConflict`.
3. Сервер работает с текстом буфера, а не с диском, поэтому ответы для буфера верны. Остальные документы свои ответы сбросили.
4. Если пользователь загружает версию с диска, приходит `docPatched`, дальше как в шагах 4 и 5 выше. Если он сохраняет свою, это обычное сохранение.

Агент, который правит через IDE, меняет буфер, а не файл, поэтому здесь это обычная правка с сохранением.

## Серверы, которые узнают о правке только после сохранения

java-analyzer, jdtls, vtsls, rust-analyzer, gopls и clangd видят несохранённую правку, это проверено в замере. У сервера, который её не видит, реализация из A для интерфейса из того же A не появится до следующей правки A. Соседние документы обновятся. Принимаем: список таких серверов завести не из чего, а лишний проход мешает всем.

Ещё одно следствие. Если сервер не ответил на запрос по одной позиции, бэкенд отдаёт для неё пустой список, и он попадает в кеш. Раньше такую дыру случайно закрывало следующее сохранение, теперь её закроет правка, изменение другого файла или готовность сервера. Отдельно чинить не будем: отличить такой пустой список от настоящего фронтенд не может.

Отозванный или упавший запрос целиком мы видим, и его сохранение перепрашивает, как раньше:

- проход маркеров или линзы помечает кеш документа неполным (`MarkerCache.incomplete`): при отмене со стороны сервера (`ContentModified`) и при ошибке, кроме `unavailable`. Отмену из-за своей правки или навигации не считаем;
- неполный кеш считается устаревшим, поэтому сохранение и фокус запускают проход, а `markersOf` заводит кеш заново и спрашивает всё. Полученные ответы не бережём: случай редкий;
- сам по себе неполный кеш ничего не запускает, цикла повторов нет. При `unavailable` работают `gutterBackoff` и `unsupported`, как раньше;
- маркеры рекурсии и лямбд держат ответы в `memo` и не кладут туда оставшееся без ответа. На сохранение своего файла они перезапускают проход без сброса `memo` и спрашивают только недостающее. Вызовы, для которых сервер не находит определения, тоже спрашиваются при каждом сохранении, как и раньше.

Ошибку запроса `subtypes` (запасной путь для Pyrefly) по-прежнему проглатываем без пометки.

`onServerSettled` по-прежнему сбрасывает всё. Если сервер после сохранения надолго занят (проверка проекта, сборка), полный проход запустит он. В замере таких событий не было, поэтому смотрим это в приложении на rust-analyzer и jdtls.

## Удалённые проекты

Наблюдатель и документы живут на сервере разработки. `fsChanged` и `docPatched` идут оттуда по одному соединению, и порядок между ними сохраняется. Задержка сети ничего не ломает: если пользователь успел напечатать, текст уже другой, и старые ответы к нему не подойдут. Если путь в событии записан иначе, чем у документа (например, через символическую ссылку), условие не выполнится, и будет обычный полный проход. Это вывод по коду, на удалённом проекте не запускали.

## Delta

Не нужна, `skip_specs: true` остаётся. Маркеры и линзы показывают то же самое, меняется число запросов к языковому серверу, а это внутреннее поведение. Спеки о маркерах в `openspec/specs/` нет.

## Черновик PR

Title: `perf(navigation): keep a saved document's inheritance markers`

Заполнено по коммиту 01be22700.

```markdown
## What and why

Saving a file made the inheritance gutter icons and the implementations lens ask the language server for everything again, although the text had not changed. Every `fsChanged`, the echo of our own save included, invalidated the answers of all documents. On a large TypeScript file the repeated pass kept vtsls busy for about 16 s.

When exactly one file was written and nothing was removed, that document now keeps its answers and a running pass is not restarted. Other open documents still refresh, because the saved file may contain a new implementation. A change made outside the IDE reaches an open document as an edit, which invalidates its answers as before. Python files are left out: their inheritance graph only takes in edited classes on save.

No visible change.

## How it was verified

- New tests in `lineMarkers.test.ts`, `implementationLens.test.ts` and `recursionGutter.test.ts`: two open documents, a save reported as `modified` and as `created`, a save in the middle of a pass, a save after switching tabs. 6 of them fail on main, each on a repeated request for the saved file; all pass here. More tests cover a request the server withdrew or failed: the next save asks again.
- Guard tests that pass before and after: a new, closed or removed file, two files saved together, an external change of an open file, a class added to a Python file.
- `pnpm typecheck`, `pnpm lint`, `pnpm format:check`, `pnpm knip`, `pnpm build`: pass. `pnpm test`: 44119 passed, 59 skipped, 2 failed: `scripts/smoke-paths.test.ts` fails the same way on main, `leadingCommentDoc.test.ts` passes when run alone. `pnpm e2e` for the gutter and lens specs: 7 passed.
- One save without further edits, the real gutter and lens code against real servers, median, same machine, against the base:

| File | Server | Requests before | Requests after | Pass before | Pass after |
|---|---|---|---|---|---|
| `document.ts`, 1620 lines | vtsls | 138 | 0 | 15.9 s | none |
| `api.ts`, 1358 lines | vtsls | 104 | 0 | 10.9 s | none |
| Dubbo `URL.java`, 1878 lines | java-analyzer | 407 | 0 | 0.54 s | none |

  Rechecked on the final commit: 0 requests on `document.ts`; on `URL.java` 0 in most repeats, and a full pass again where java-analyzer had withdrawn an answer during the previous pass.

- In the running app, before the re-ask of withdrawn answers was added (macOS 15.8.4, TypeScript, two files side by side): saving the edited file asked nothing for it and the other file refreshed; adding an implementation and saving raised the count in the other file; saving on tab switch and coming back asked nothing; an external change updated text and markers; with unsaved edits the conflict was shown and the markers followed the buffer, then the disk version after loading it. Python: a subclass added to the same file was marked after saving. Rust: saving started no new pass.

Not tested: Windows, Linux, remote projects, jdtls in the running app.

## Review focus

A server that only sees an edit after the file is saved will not show an implementation added in the saved file itself until its next edit. java-analyzer, jdtls, vtsls, rust-analyzer, gopls and clangd all see unsaved edits.

The repeated pass after a save also refilled the answers about files no editor has open. Now the first pass after the next edit asks for them again: on `URL.java` 409 requests instead of 396 (0.55 s instead of 0.51 s), still far below the 407 the save no longer sends.
```

## Итог

PR #14132 влит 2026-12-26, коммит fbc6799c4. Код совпадает с нашим.

Не проверяли: Java на jdtls в приложении (сервер в нём не установлен), Windows, Linux, удалённые проекты. Если jdtls после сохранения надолго занят, полный проход может запустить его готовность, как и до правки.
