# Design

## Context

Разбор причины по шагам — в proposal.md, раздел «Why». Здесь только то, что влияет на выбор фикса.

- `loadSupport(desc)` в `src/editor/core/cm/languages.ts` кеширует промис загрузки в `supports: Map<string, …>` по `desc.name`. Ключ по имени стоит с первого открытого коммита (`9a2025b76 Initial open-source release`), обоснования в коде и истории нет.
- Под одним именем могут жить разные объекты режима: зарегистрированный фичей (`registerLanguageMode`, сейчас только `HTTP` от HTTP-клиента) и встроенный из `@codemirror/language-data`. Свои режимы (`OWN_MODES`) с встроенными не конфликтуют: `findLanguageDescription` во всех ветках подменяет встроенный режим своим с тем же именем.
- Соседние кеши уже по объекту: `patched` и `fencedProxies` — `WeakMap<LanguageDescription, …>`. `patchSupport` пишет готовый режим в `desc.support` того объекта, который загружали, а `loadedSupport(desc)` читает оттуда же.
- `loadSupport` вызывают 12 мест вне `languages.ts` (`git grep` по `upstream/main`, без тестов). Все получают `desc` из `findLanguageDescription` / `languageDescriptionFor`, то есть одни и те же объекты-синглтоны модуля.
- Фикс идёт PR-ом в `l0ng-ai/openidea`, поэтому база — `upstream/main`, а не `fork-tooling`.

## Goals / Non-Goals

**Goals:**

- Разные объекты режима с одинаковым именем загружаются и кешируются независимо.
- Тест на vitest воспроизводит баг без запуска приложения.

**Non-Goals:**

- Менять, какой режим выбирает `findLanguageDescription` (решение 2).
- Переключать уже открытые документы, когда режим фичи регистрируется позже.

## Decisions

### Решение 1. Кеш `loadSupport` по объекту режима

Меняем ключ `supports` с `desc.name` на сам `desc`: тип `Map<LanguageDescription, Promise<LanguageSupport | null>>`, те же `get` / `set` / `delete` в `loadSupport`. Обычный `Map`, не `WeakMap`: объекты режимов — синглтоны модуля и живут всё время работы, а `Map` проще отлаживать.

Почему так: причина — кеш склеивает два разных режима, и этот вариант убирает именно её. Он закрывает все три подтверждённых пути (Markdown, `language=http`, мобильная сборка) и не меняет, какой режим где выбирается. Диф — три-четыре строки в одной функции.

Альтернативы:

- A. В `findLanguageDescription` после поиска без регистра сначала проверять `_languageMode(loose.name)`, потом `OWN_MODES`. Закрывает Markdown и `language=http`, но не мобильную сборку: там старый режим приходит из точного поиска до регистрации фичи. К тому же меняет подсветку блоков ` ```http ` — это видимое поведение, его не просили. Отклонено как основной фикс, оставлено как решение 2.
- C. Убрать старый `HTTP` из `BUILTIN_MODES`. Ломает запасной вариант, на который рассчитывает `languages/http.toml` (мобильная сборка до запуска HTTP-клиента, e2e без фичи), и не защищает от следующего режима фичи с тем же именем, что у встроенного. Отклонено.
- D. Сбрасывать запись `supports` по имени в `registerLanguageMode`. Закрывает мобильную сборку, но не Markdown: там старый режим кешируется уже после регистрации. Плюс `editor/api.ts` начинает знать о кеше в `editor/core`. Отклонено.

### Решение 2. Блок ```http в Markdown не трогаем

Блок ` ```http ` и строка после `language=http` по-прежнему получают старый режим из `@codemirror/language-data`. С решением 1 это больше не портит `.http`-файлы. Перевести их на режим HTTP-клиента можно альтернативой A одной строкой, но это отдельное видимое изменение. Предлагаем его отдельным PR, если захотим (открытый вопрос в proposal.md).

### Решение 3. Тест в `src/editor/core/cm/languages.test.ts`

Рядом уже есть тесты `fencedCodeMode` и `loadSupport` (TOML, properties). Импорт из `@/features/…` в тестах `editor/core` встречается (`prefs.test.ts`, `preview.test.ts`), а e2e-фикстура `e2e/httpHighlight.fixture.ts` так же регистрирует настоящий `httpLanguageDescription`. Берём настоящий режим, а не заглушку, чтобы тест ловил ровно пользовательский случай.

Шаги теста:

1. `registerLanguageMode(httpLanguageDescription)`, снятие — в `finally`.
2. Загрузить блок: `fencedCodeMode("http")`, у `LanguageDescription` вызвать `load()`.
3. `loadSupport(findLanguageDescription("HTTP", "/p/requests.http")!)` и проверить, что `support.language` — это `httpLanguage` из `src/features/http-client/language.ts`.

Второй тест — мобильный путь: до регистрации загрузить `findLanguageDescription("HTTP", "/p/a.http")` (старый режим), потом зарегистрировать режим HTTP-клиента и проверить шаг 3. Кеш модульный и общий для файла тестов, поэтому оба теста не должны зависеть от порядка: с фиксом у каждого объекта своя запись, без фикса оба падают в любом порядке, потому что старый режим загружается первым в каждом из них.

### Issue и PR

`CONTRIBUTING.md` и `.github/pull_request_template.md` issue перед PR не требуют: «If it resolves an issue, link it with `Closes #123`» — только если issue уже есть. Для багфикса требуют другое: воспроизвести проблему или написать тест, который падает до фикса, проверить соседние места с той же причиной и заполнить «How it was verified». Решения мейнтейнера не нужно: поведение по умолчанию и раскладку мы не меняем. Значит, открываем PR сразу, без issue. Строку `Closes #` в шаблоне убираем.

Поиск через `gh search issues` / `gh search prs` по `l0ng-ai/openidea` (запросы: «http highlighting», «http syntax highlighting», «.http highlight», «HTTP mode», «fenced http», «loadSupport», «languageMode», «http file colors», «http-client highlighting», «request file highlighting», «http client colours», «highlighting lost restart», «http no highlighting», «markdown http block», PR с «http-client» в тексте) ничего про этот баг не нашёл. Последний запрос (открытые issue со словом «highlighting») упёрся в лимит GitHub API и не выполнился.

Ветка — `fix/http-highlight-mode-cache` от `upstream/main` в отдельном worktree `.worktrees/http-highlight`, без upstream-трекинга. Заголовок PR в стиле Conventional Commits: `fix(editor): keep .http highlighting after a Markdown http block`.

## Risks / Trade-offs

- Два объекта с одним именем теперь загружаются дважды (старый `HTTP` и режим HTTP-клиента). Цена — один лишний ленивый импорт `legacy-modes/mode/http`, и то только если пользователь открыл блок ` ```http `. Приемлемо.
- Кто-то мог рассчитывать, что `loadSupport` с другим объектом того же имени вернёт уже загруженный режим. Таких мест не нашли: все вызовы получают `desc` из `findLanguageDescription` (см. «Context»). Проверка — полный `pnpm test` и e2e подсветки.
- Мобильный сценарий проверяем только тестом, на телефоне не воспроизводили.

## Что проверили при apply

- Сценарий с Markdown: тест из решения 3 (без фикса падает, с фиксом проходит) и скриншоты до и после в Islands Light и Islands Dark.
- Сценарий с `language=http`: разовый vitest-тест, который падает без фикса и проходит с ним. В репозиторий он не вошёл.
- Мобильный сценарий: только второй тест из решения 3, на телефоне не запускали.
