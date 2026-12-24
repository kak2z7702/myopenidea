# Индекс конфигурации Spring пересобирается целиком после любой сохранённой правки

Тип — производительность. Нашли при статическом ревью main. Механизм виден в коде, размер стоимости не измеряли.

## Проблема

1. Пользователь запускает Find Usages по любому символу Java (`references_streaming` в `crates/ide-lsp/src/lib.rs` при `project_wide` всегда добавляет поиск по конфигурации), делает Ctrl+клик внутри `@Value` или по ключу в `application.yml`. Расширение `java-usages` в JDT LS зовёт `ConfigurationCommand.index` и затем `build` (`java/java-usages/src/ai/openidea/configuration/ConfigurationCommand.java:225-318`).
2. `build` обходит все корни исходников проекта и для каждой единицы компиляции читает `unit.getSource()`.
3. Единица становится кандидатом, если в тексте есть `ConfigurationProperties`, `Value`, `getProperty` или `getRequiredProperty` (`ConfigurationCommand.java:286`). Проверка идёт по подстроке. `Value` входит в `getValue`, `valueOf`, `@JsonValue`, `ValueObject` и имена типов с этим словом, так что проходит почти каждый файл.
4. Для каждого кандидата `Builder.parse` создаёт `ASTParser` с `setResolveBindings(true)` (около `ConfigurationCommand.java:367`). Это полное разрешение привязок на файл, до `MAX_UNITS = 20_000` файлов.
5. Результат лежит в кэше по проекту, но валиден только при `cached.revision == REVISION` (`ConfigurationCommand.java:235` и дальше). `REVISION` одна статическая переменная на весь процесс JDT LS (`:34`).
6. Слушатель `JavaCore.addElementChangedListener` увеличивает `REVISION`, когда `affects(delta)` истинно (`:53`). Для единицы компиляции флаг `F_CONTENT` не игнорируется (`:80-85`: его сбрасывают только для элементов выше единицы), поэтому любое сохранённое изменение любого `.java` в любом проекте поднимает счётчик.
7. Здесь расходится: после одного сохранения в проекте A следующий запрос конфигурации в A (и в B тоже) не находит валидного кэша и заново читает и разбирает весь проект. Несохранённые правки меняют дайджест рабочих копий на каждое нажатие клавиши, и пересборка происходит и пока пользователь печатает в открытом файле.
8. Дедлайн в 30 секунд есть только у фонового прогрева (`ConfigurationWarmup.java:35`). У запроса по требованию дедлайна нет, только токен отмены.

Где именно проблема: счётчик ревизий общий для всех проектов и сбрасывает кэш на любое сохранение, а построение индекса разбирает почти все файлы с привязками вместо тех, где ключи действительно есть.

## Что меняем

- Делаем предфильтр точным. Вместо подстроки `Value` ищем `org.springframework.beans.factory.annotation`: без импорта или полного имени из этого пакета аннотацию `@Value` не написать. Остальные три подстроки (`ConfigurationProperties`, `getProperty`, `getRequiredProperty`) оставляем. Набор найденных ключей при этом не меняется.
- Это первый и достаточный шаг. Два следующих берём, только если замер после него покажет, что пересборка всё ещё заметна.
- Ведём ревизию по проекту (по `delta.getElement().getJavaProject()`), а не общую. Если получится, пересобираем только изменённые единицы, а не весь проект.
- Даём запросу по требованию бюджет времени: по исчерпании отдаём то, что есть, с признаком `incomplete`, а не держим запрос.

## Не меняется

- Состав результата для полностью собранного индекса: те же ключи, те же места.
- Кэш метаданных библиотек (`ARCHIVES`) и его сброс при смене classpath.
- Фоновый прогрев и его 30-секундный дедлайн.
- Протокол команд `openidea.java.configuration.*` между IDE и расширением.

## Критерий проверки

- `pnpm eval` по Java (навигация, использования) до и после: результаты те же, времена не хуже. Не запускали.
- `language_smoke` для Java на фикстуре из `fixtures/` (`cargo test -p ide-host --test language_smoke -- --ignored --exact java`). Не запускали.
- Замер: на Spring Boot проекте в несколько тысяч классов смотрим `parsedUnits` (его уже отдаёт расширение) и время первого запроса после сохранения одного символа. Не измеряли.

## Открытые вопросы

- Сколько файлов в реальных проектах проходит нынешний предфильтр и сколько пройдёт новый: не проверяли.
- Хватит ли ревизии по проекту, или нужна пофайловая инвалидация: не проверяли, зависит от замера.
- Нужен ли бюджет на запрос по требованию: что показывать пользователю при неполном индексе, надо решить вместе с тем, кто делает интерфейс навигации.

## Решение

- Решение: берём.
- Приоритет P2 (наша оценка, не измерение). Сложность: точный предфильтр S, ревизия по проекту и бюджет времени M.
- Зависимости и общие файлы: `ConfigurationCommand.java`, `ConfigurationWarmup.java` в `java/java-usages/`. Меняется Java-расширение, нужна пересборка встроенных бандлов (`ide-sdk` / `ide-tools`). С остальными review-java-* общих файлов нет.

## Сверка 2026-12-22

Сверяли с upstream/main 87f5a2882 чтением кода, ничего не запускали.

- Живой, польза средняя. По умолчанию Java обслуживает java-analyzer, jdtls — запасной (`fallback = true` в `languages/java.toml`), поэтому касается только тех, кто работает на jdtls. У них после каждого сохранения Find Usages запускает в jdtls разбор почти всех файлов проекта с привязками. Проект без Spring платит так же. #2011 убрал повторное чтение метаданных библиотек и показывает использования Java раньше, но поиск всё равно ждёт индекс до конца.
- Точный предфильтр: сложность S, риск низкий. Нужны пересборка `openidea-java-usages.jar` и версии расширения.
- Доказательство: `parsedUnits` в ответе команды до и после, сценарий в `java/java-usages/tests/configuration.py`, `pnpm eval`.

## Текст для GitHub issue

Title: Java: Spring configuration index re-parses nearly every file after any saved edit in any project

**Summary**

The configuration index of the `java-usages` JDT LS extension is invalidated by a single process-wide revision counter, and its lexical pre-filter lets almost every Java file through to a full binding-resolving parse. After one saved edit, the next configuration lookup rebuilds the index of the whole project. Found by code reading; the mechanism is clear from the code, the cost was not measured.

**Mechanism**

1. A configuration lookup (Ctrl+click on `@Value`, a key in `application.yml`, Find Usages) calls `ConfigurationCommand.build` (`java/java-usages/src/ai/openidea/configuration/ConfigurationCommand.java:225-318`).
2. `build` reads every compilation unit of every source root with `unit.getSource()`.
3. A file is a candidate if it contains the substring `ConfigurationProperties`, `Value`, `getProperty` or `getRequiredProperty` (`ConfigurationCommand.java:286`). `Value` matches `getValue`, `valueOf`, `@JsonValue`, `ValueObject` and so on, so nearly every file passes.
4. Each candidate is parsed with `ASTParser` and `setResolveBindings(true)` (`Builder.parse`, about line 367), up to `MAX_UNITS = 20_000`.
5. The cached index is reused only if `cached.revision == REVISION` (`:235`). `REVISION` is one static counter for the whole JDT LS process (`:34`).
6. The element-change listener increments it when `affects(delta)` is true (`:53`). `F_CONTENT` is only masked for elements above compilation units (`:80-85`), so a saved change to any `.java` file in any project bumps it.
7. After one save in project A, the next lookup in A (or B) misses the cache and re-reads and re-parses the whole project. Unsaved edits change the working-copy digest on every keystroke, so the same happens while typing.
8. Only the background warm-up has a deadline (30 s, `ConfigurationWarmup.java:35`). An on-demand lookup is bounded only by the cancel token.

**Expected vs actual**

- Expected: a one-character save costs work proportional to the changed file; unrelated projects keep their index.
- Actual: the whole project is re-read and most files re-parsed with bindings.

**Proposed fix**

- Use a precise pre-filter (`@Value(`, `@ConfigurationProperties`, `.getProperty(`, `.getRequiredProperty(`), ideally an AST check without bindings first and binding resolution only for hits.
- Keep the revision per project and, if feasible, re-parse only changed units.
- Give the on-demand build a time budget and return `incomplete` instead of blocking.

**How to verify**

Not measured. Suggested: on a Spring Boot fixture with a few thousand classes, record `parsedUnits` (already returned to the client) and the time of the first lookup after a one-character save, before and after. For regressions in results, run `pnpm eval` (Java) and the Java `language_smoke` test. Neither was run for this issue.
