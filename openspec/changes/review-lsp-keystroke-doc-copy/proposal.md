# Не копировать весь текст документа в LspManager на каждое нажатие

Тип — производительность. Нашли при статическом ревью main. Путь в коде подтверждён, стоимость мы не измеряли.

## Проблема

1. Пользователь вводит символ. `DocumentObserver::changed` (`crates/ide-host/src/project.rs:3837-3846`) вызывает `LspManager::did_change`, дальше `sync_change`.
2. В конце `sync_change` вызывается `schedule_injections(doc)` (`crates/ide-lsp/src/lib.rs:2233`). Тот берёт `self.snapshot(doc)`: `DocSnap` с клоном `Arc<DocText>` (`lib.rs:339-345`, `lib.rs:2365-2380`). Снимок уезжает в задачу, которая спит 300 мс, а потом сравнивает только `snap.version` (`crates/ide-lsp/src/injections.rs:107-118`).
3. Ранний выход в `schedule_injections` срабатывает, только если провайдера инъекций нет. Но `ide-host` ставит провайдер каждому проекту (`crates/ide-host/src/project.rs:400`, `crates/ide-host/src/plugins/injections.rs:122-136`), так что снимок берётся всегда.
4. Следующий символ приходит раньше чем через 300 мс, как при обычном наборе. `sync_change` под глобальным замком `docs` вызывает `Arc::make_mut(&mut d.text)` (`lib.rs:2162`).
5. Здесь расходится: `Arc` разделён со снимком из шага 2, поэтому `make_mut` клонирует весь `DocText` — строку целиком и `Vec<usize>` начал строк. Происходит это на каждое нажатие и под замком `docs`. Все остальные операции LSP (запросы, поиск документа в `publishDiagnostics`, `open_transient`) в это время ждут.
6. То же самое происходит постоянно, когда один файл открыт дважды (вкладка редактора и панель diff): `lib.rs:2217-2225` раздаёт обоим документам один `Arc`, и счётчик ссылок не опускается до 1. И то же, пока любой запрос держит `DocSnap` — completion и hover в полёте почти на каждое нажатие.
7. На серверы уходят файлы до `DEFAULT_CODE_INSIGHT_LIMIT_MB` = 5 МБ, в настройках до 50 МБ (`crates/ide-core/src/settings.rs:1703-1704`). Значит, одно нажатие может копировать мегабайты.
8. Бенчмарк `crates/ide-lsp/benches/did_change.rs` собирает менеджер через `with_launcher` без провайдера инъекций и не держит снимков, так что этой стоимости он не видит. Кроме того, `lsp/did_change_incremental_1mb` в `perf/lib/rust.ts:60` помечен как `OBSERVE_ONLY`, бюджета в `perf/budgets.json` у него нет.

Где именно проблема: `make_mut` на `Arc`, который фоновые задачи держат постоянно.

## Что меняем

- В `schedule_injections` захватываем только `version` (читаем под замком), а не весь снимок. Это убирает копию на каждое нажатие в обычном случае.
- Для случаев с общим путём и запросами в полёте делаем копию дешёвой: храним текст в персистентной структуре (rope, например `ropey`; есть ли он уже в `ide-text`, не проверяли) или держим `DocText` неизменяемым и строим новую версию из старой плюс правка без полного клона. Какой вариант — решаем при взятии в работу, это отдельный объём.
- Расширяем `benches/did_change.rs`: ставим провайдер инъекций и второй документ на тот же путь.

## Не меняется

- Содержимое и порядок `didChange`, которые уходят на серверы.
- Debounce инъекций 300 мс и его условие (версия не поменялась).
- Общий текст у двух документов одного пути: серверу по-прежнему виден один документ.

## Критерий проверки

`pnpm perf:rust`, бенч `lsp/did_change_incremental_1mb` до и после, с расширенным бенчем. Не измеряли. Для первой части (только версия в `schedule_injections`) достаточно показать, что в расширенном бенче время на нажатие не растёт с размером файла.

## Открытые вопросы

- Насколько это заметно на практике (мс на нажатие для файла 1–5 МБ), не измеряли.
- Переводить ли бенч из `OBSERVE_ONLY` в бюджет после фикса? Бюджеты меняют люди, это вопрос к мейнтейнеру.
- Rope трогает много мест, где берётся `text.as_str()`. Стоит ли ограничиться первой частью и посмотреть цифры?

## Текст для GitHub issue

Title: LSP: every keystroke deep-copies the LSP manager's copy of the document under the global docs lock

**Summary**

`sync_change` mutates the document text with `Arc::make_mut`, but the `Arc` is almost always shared (the injection debounce task, in-flight requests, a second view of the same file). So each keystroke clones the full text plus its line index while holding the global `docs` lock. Confirmed by reading the code; the cost was not measured.

**Mechanism**

1. A keystroke reaches `DocumentObserver::changed` (`crates/ide-host/src/project.rs:3837-3846`), which calls `LspManager::did_change` and `sync_change`.
2. At the end of `sync_change`, `schedule_injections(doc)` (`crates/ide-lsp/src/lib.rs:2233`) takes `self.snapshot(doc)`, a `DocSnap` holding a clone of `Arc<DocText>` (`lib.rs:339-345`, `lib.rs:2365-2380`), and moves it into a task that sleeps 300 ms and then only compares `snap.version` (`crates/ide-lsp/src/injections.rs:107-118`).
3. The early return in `schedule_injections` never applies in the app: an injection provider is installed for every project (`crates/ide-host/src/project.rs:400`, `crates/ide-host/src/plugins/injections.rs:122-136`).
4. The next keystroke arrives within 300 ms. `sync_change` calls `Arc::make_mut(&mut d.text)` under the `docs` lock (`lib.rs:2162`).
5. Because the `Arc` is shared with the snapshot, `make_mut` clones the whole `DocText` (the `String` and the `Vec<usize>` of line starts). Every other LSP operation waiting on `docs` stalls meanwhile.
6. The same happens permanently when a file is open twice (editor tab plus diff pane, `lib.rs:2217-2225` gives both the same `Arc`) and whenever a request holds a `DocSnap` (completion/hover in flight).
7. Files up to `DEFAULT_CODE_INSIGHT_LIMIT_MB` = 5 MB (configurable to 50, `crates/ide-core/src/settings.rs:1703-1704`) are synced, so one keystroke can copy megabytes.
8. `crates/ide-lsp/benches/did_change.rs` uses `with_launcher` with no injection provider and holds no snapshots, so it does not see this. `lsp/did_change_incremental_1mb` is also listed as `OBSERVE_ONLY` in `perf/lib/rust.ts:60` and has no budget.

**Expected vs actual**

- Expected: an incremental edit costs roughly the size of the edit.
- Actual: an incremental edit usually costs a full copy of the document, under the global lock.

**Proposed fix**

- In `schedule_injections`, capture only the version instead of the whole snapshot. This removes the per-keystroke clone in the common case.
- For the shared-path and in-flight-request cases, make the copy cheap: a persistent rope, or an immutable `DocText` where the new version is built from the old one plus the edit.
- Extend `benches/did_change.rs` with an injection provider and a second document on the same path.

**How to verify**

`pnpm perf:rust` (`lsp/did_change_incremental_1mb`) before and after, with the extended bench. Not measured yet.

## Решение

- Решение: берём с поправкой
- Приоритет: P2, сложность S
- Что поправить в proposal перед apply: основное объяснение ошибочно. В Rust edition 2024 `async move` в injections.rs:113-118 использует только snap.version, snap.text 300 мс не удерживается, обязательная глубокая копия на каждое нажатие не доказана. Реальное разделение Arc подтверждено в lib.rs:2217-2225 и при запросах completion и hover (Arc::make_mut копирует String и индекс строк). Взять дешёвое чтение версии вместо двух snapshot и раздельные бенчмарки для провайдера, второго документа и удерживаемого снимка. Переход на rope отложить до измерений (отдельная задача L). Критерий «время не зависит от размера файла» убрать: DocText::apply двигает хвост String.
- Порядок и зависимости: параллельно с LSP minor №1; общий владелец benches/did_change.rs, измерения общие. Файлы: ide-lsp/src/{injections,lib}.rs. Не начинать общую переработку sync_change одновременно со scope.rs и injections.rs.
- Не проверено: реальные задержки и размеры копий.
