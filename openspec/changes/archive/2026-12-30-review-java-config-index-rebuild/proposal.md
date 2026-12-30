# Индекс конфигурации Spring пересобирается целиком после любой сохранённой правки

Тип — производительность. Нашли при статическом ревью main, потом измерили: см. «Замер» в конце. Берём только точный предфильтр.

## Проблема

1. Пользователь запускает Find Usages по любому символу Java (`references_streaming` в `crates/ide-lsp/src/lib.rs` при `project_wide` всегда добавляет поиск по конфигурации), делает Ctrl+клик внутри `@Value` или по ключу в `application.yml`. Сам Find Usages показывает использования Java сразу, а индекса ждёт параллельно и крутит индикатор до его готовности. Переход по ключу ждёт индекс целиком. Расширение `java-usages` в JDT LS зовёт `ConfigurationCommand.index` и затем `build` (`java/java-usages/src/ai/openidea/configuration/ConfigurationCommand.java:225-318`).
2. `build` обходит все корни исходников проекта и для каждой единицы компиляции читает `unit.getSource()`.
3. Единица становится кандидатом, если в тексте есть `ConfigurationProperties`, `Value`, `getProperty` или `getRequiredProperty` (`ConfigurationCommand.java:286`). Проверка идёт по подстроке. `Value` входит в `getValue`, `@JsonValue`, `ValueObject` и имена типов с этим словом. В четырёх открытых проектах проходит 15–30% файлов, а `@Value` есть в единицах.
4. Для каждого кандидата `Builder.parse` создаёт `ASTParser` с `setResolveBindings(true)` (около `ConfigurationCommand.java:367`). Это полное разрешение привязок на файл, до `MAX_UNITS = 20_000` файлов.
5. Результат лежит в кэше по проекту, но валиден только при `cached.revision == REVISION` (`ConfigurationCommand.java:235` и дальше). `REVISION` одна статическая переменная на весь процесс JDT LS (`:34`).
6. Слушатель `JavaCore.addElementChangedListener` увеличивает `REVISION`, когда `affects(delta)` истинно (`:53`). Для единицы компиляции флаг `F_CONTENT` не игнорируется (`:80-85`: его сбрасывают только для элементов выше единицы), поэтому любое сохранённое изменение любого `.java` в любом проекте поднимает счётчик.
7. Здесь расходится: после одного сохранения в проекте A следующий запрос конфигурации в A (и в B тоже) не находит валидного кэша, заново читает все файлы проекта и его зависимостей в рабочей области и разбирает кандидатов. Несохранённая правка меняет дайджест рабочих копий, и следующий запрос тоже пересобирает индекс. Сам набор текста пересборку не запускает: она идёт только по запросу.
8. Дедлайн в 30 секунд есть только у фонового прогрева (`ConfigurationWarmup.java:35`). У запроса по требованию в расширении дедлайна нет, только токен отмены. Ждёт его IDE не дольше 30 секунд (`LONG_TIMEOUT` в `crates/ide-lsp/src/lib.rs`), после чего показывает результат без ключей конфигурации.

Где именно проблема: счётчик ревизий общий для всех проектов и сбрасывает кэш на любое сохранение, а построение индекса разбирает с привязками в несколько раз больше файлов, чем нужно. Замер показал, что почти всё время уходит на второе.

## Что меняем

- Делаем предфильтр точным. Вместо подстроки `Value` ищем `org.springframework.beans.factory.annotation.Value` или `org.springframework.beans.factory.annotation.*`: без одного из них аннотацию `@Value` не написать. Одного имени пакета мало: под него попадает каждый файл с импортом `@Autowired`. Остальные три подстроки (`ConfigurationProperties`, `getProperty`, `getRequiredProperty`) оставляем. Набор найденных ключей при этом не меняется.
- Уточнение 2026-12-29: утверждение выше неверно. В самом пакете `org.springframework.beans.factory.annotation` аннотация пишется без импорта, поэтому ищем не импорт, а саму аннотацию с именем `Value` (tasks.md, п. 2 и 3).
- Больше ничего не меняем. Ревизию по проекту и бюджет времени не берём: после точного предфильтра пересборка заняла 0,4 с на проекте Spring Boot и 1,3 с на Dubbo.

## Не меняется

- Состав результата для полностью собранного индекса: те же ключи, те же места.
- Кэш метаданных библиотек (`ARCHIVES`) и его сброс при смене classpath.
- Фоновый прогрев и его 30-секундный дедлайн.
- Протокол команд `openidea.java.configuration.*` между IDE и расширением.

## Критерий проверки

- `pnpm eval` по Java (навигация, использования) до и после: результаты те же, времена не хуже. Не запускали.
- `java/java-usages/tests/configuration.py` проходит. С прототипом прошёл.
- `language_smoke` для Java на фикстуре из `fixtures/` (`cargo test -p ide-host --test language_smoke -- --ignored --exact java`). Не запускали.
- Замер: на Spring Boot проекте в несколько тысяч классов смотрим `parsedUnits` (его уже отдаёт расширение) и время первого запроса после сохранения одного символа. Измерили, см. «Замер».

## Открытые вопросы

- Сколько пользователей работает на jdtls: данных у нас нет.
- Обход типов `@ConfigurationProperties` может не закончиться за 30 секунд (см. «Замер»). Это другая причина, предфильтр её не лечит. Ей занимается отдельный change `review-java-config-index-explosion`.

## Решение

- Решение: берём часть, только точный предфильтр.
- Приоритет P3 (наша оценка): выигрыш большой, но только у тех, кто работает на jdtls. Сложность S.
- Зависимости и общие файлы: `ConfigurationCommand.java` в `java/java-usages/`. Меняется Java-расширение, нужна пересборка встроенных бандлов (`ide-sdk` / `ide-tools`). С остальными review-java-* общих файлов нет.

## Сверка 2026-12-22

Сверяли с upstream/main 87f5a2882 чтением кода, ничего не запускали.

- Живой, польза средняя. По умолчанию Java обслуживает java-analyzer, jdtls — запасной (`fallback = true` в `languages/java.toml`), поэтому касается только тех, кто работает на jdtls. У них после каждого сохранения первый Find Usages запускает в jdtls разбор с привязками 15–30% файлов. Проект без Spring платит так же: раннего выхода в `build` нет, это видно по коду. #2011 убрал повторное чтение метаданных библиотек и показывает использования Java раньше, но поиск всё равно ждёт индекс до конца.
- Точный предфильтр: сложность S, риск низкий. Нужны пересборка `openidea-java-usages.jar` и версии расширения.
- Доказательство: `parsedUnits` в ответе команды до и после, сценарий в `java/java-usages/tests/configuration.py`, `pnpm eval`.

## Текст для GitHub issue

Title: Java (jdtls): Spring configuration index parses far more files than needed after every edit

**Summary**

With jdtls as the Java server, the first configuration lookup after any edit rebuilds the Spring configuration index of the `java-usages` extension. Its lexical pre-filter looks for the substring `Value`, so most of the files it parses with bindings have no configuration keys. On Apache DolphinScheduler (2,013 Java files visible from the API module) each rebuild takes 4.6 s. A precise filter brings it to 0.4 s with an identical index. The default server, java-analyzer, is not affected.

**Mechanism**

1. Find Usages on any Java symbol, Go to Definition inside `@Value`, and Go to Definition or Find Usages on a configuration key call `ConfigurationCommand.build` (`java/java-usages/src/ai/openidea/configuration/ConfigurationCommand.java`).
2. A saved or unsaved Java edit makes the cached index stale, so the next lookup rebuilds it.
3. `build` reads every compilation unit of the project and its workspace dependencies. A file is a candidate if it contains `ConfigurationProperties`, `Value`, `getProperty` or `getRequiredProperty`. `Value` also matches `getValue`, `@JsonValue`, `ValueObject` and so on.
4. Each candidate is parsed with `setResolveBindings(true)`. This is 97% of the rebuild time.

Find Usages shows the Java usages first, but keeps loading until the index is ready. Navigation from a key shows nothing until then.

**Expected vs actual**

- Expected: only files that can contain a configuration key are parsed with bindings.
- Actual: 298 files are parsed where 36 are enough.

**Proposed fix**

Replace the `Value` substring with `org.springframework.beans.factory.annotation.Value` or `org.springframework.beans.factory.annotation.*`. The package name alone is not enough: it matches every file that imports `@Autowired` (231 files, 3.8 s).

**Measurements**

jdtls 1.63.0, Apple Silicon, 10 cores. First lookup after saving a one-character edit, median of 5:

| Project                      | Now              | Precise filter  |
| ---------------------------- | ---------------- | --------------- |
| DolphinScheduler, API module | 298 files, 4.6 s | 36 files, 0.4 s |
| Dubbo 3.3.0 as one project   | 443 files, 5.0 s | 90 files, 1.3 s |

Dubbo was measured without `DubboConfigurationProperties.java`: the type walk in `Builder.bind` does not finish on it, with either filter. That is a separate problem.

The index entries are the same before and after on DolphinScheduler. `java/java-usages/tests/configuration.py` passes with the change.

## Замер

25 декабря 2026, upstream/main b29db1b41. Вывод: берём часть, только точный предфильтр.

Условия: macOS, Apple Silicon, 10 ядер, 32 ГБ, jdtls 1.63.0 на JDK 25, настройки из `languages/java.toml`, агент Lombok из репозитория. Закоммиченный jar побайтно совпадает со сборкой из исходников. Прототип отличается только фильтром и счётчиками времени. Прогрев не запускали.

- DolphinScheduler, Spring Boot 2.7, 2663 файла Java. Проект импортировал сам jdtls через Maven: 126 модулей, зависимости скачались. Запрос идёт из модуля `dolphinscheduler-api`, вместе с зависимостями ему видно 2013 файлов.
- Dubbo 3.3.0, 2270 файлов, один проект Eclipse без модулей Maven, библиотеки подключены.

Сколько файлов проходит фильтр, простой подсчёт по всем исходникам вместе с тестами:

| Проект           | Файлов | Сейчас     | Имя пакета | `.Value` или `.*` | Файлов с `@Value(` |
| ---------------- | ------ | ---------- | ---------- | ----------------- | ------------------ |
| DolphinScheduler | 2663   | 388 (15%)  | 361 (14%)  | 69 (3%)           | 5                  |
| Nacos            | 5502   | 1369 (25%) | 486 (9%)   | 390 (7%)          | 8                  |
| Halo             | 1517   | 450 (30%)  | 60 (4%)    | 17 (1%)           | 0                  |
| Dubbo            | 3864   | 687 (18%)  | 187 (5%)   | 135 (3%)          | 6                  |

Время запроса конфигурации на DolphinScheduler, n=5 на случай, медиана (максимум; p95 при таком числе повторов с ним совпадает):

| Случай                                                | Сейчас, 298 файлов | Имя пакета, 231 файл | `.Value` или `.*`, 36 файлов |
| ----------------------------------------------------- | ------------------ | -------------------- | ---------------------------- |
| После сохранения одного символа                       | 4,56 с (4,57)      | 3,81 с (3,98)        | 0,39 с (0,41)                |
| CPU на такой запрос                                   | 6,2 с (6,6)        | 5,3 с (8,3)          | 0,46 с (0,73)                |
| При несохранённой правке                              | 4,54 с (4,55)      | 3,80 с (3,81)        | 0,40 с (0,41)                |
| После сохранения в модуле, от которого наш не зависит | 4,52 с (4,56)      | 3,84 с (3,86)        | 0,41 с (0,42)                |
| Find Usages по полю с ключом, после сохранения        | 5,29 с (5,34)      | 4,53 с (5,03)        | 1,09 с (1,40)                |
| Повтор без изменений                                  | 14 мс (16)         | 13 мс (15)           | 14 мс (15)                   |

Закоммиченный jar, n=6: после сохранения 4,74 с (5,02), при несохранённой правке 4,69 с (5,20). Первый запрос после запуска сервера, по одному разу: 13,7 с с закоммиченным jar и 10,0 с с прототипом в нынешнем режиме. Из этих 10,0 с разбор занял 7,4 с, метаданные библиотек 1,6 с. С точным фильтром первый запрос не мерили.

На Dubbo после сохранения, n=5: сейчас 443 файла и 5,00 с (5,14), с точным фильтром 90 файлов и 1,26 с (1,29).

Что видит пользователь:

- Обычный поиск использований индекс не задерживает: 0,20 с и отдельно, и одновременно с построением. Окно со списком появляется, но индикатор загрузки крутится ещё больше четырёх секунд. Если использований в Java нет, ответ «не найдено» ждёт индекс.
- Переход из `@Value` и с ключа в `application.yml` до готовности индекса не показывает ничего.
- Дополнение не страдает: 38–49 мс во время построения против 37–43 мс без него.

Совпадение результатов: на DolphinScheduler все записи индекса одинаковы во всех трёх режимах, ключей и мест столько же. На Dubbo разошлась только одна запись, которую мы подложили нарочно: `import org.springframework.beans.factory. annotation.Value` с пробелом внутри имени. Обычный импорт, импорт со звёздочкой, полное имя и `@Value` на своей аннотации находятся. Использования составной аннотации не находятся и сейчас, Kotlin расширение не индексирует. `java/java-usages/tests/configuration.py` с точным фильтром проходит.

Почему хватает предфильтра: 97% времени построения занимает разбор кандидатов. Ревизия по проекту сэкономила бы оставшиеся 0,4 с, и только после правки в чужом модуле. Бюджет времени при таких числах не нужен.

Кого касается: тех, у кого Java обслуживает jdtls. Он включается, если java-analyzer не установлен, не запускается или несколько раз упал, и если jdtls выбран в настройках. Сколько таких людей, мы не знаем.

Попутная находка, в этот change не входит. На Dubbo с классом `DubboConfigurationProperties` индекс не построился за 300 с. `Builder.bind` обходит типы полей и геттеров до глубины 12, а посещённые типы забывает при выходе из ветки, поэтому на связанных друг с другом типах перебор растёт взрывом. Без этого файла индекс построился за 10 с; все числа по Dubbo выше сняты без него. В IDE такой запрос оборвётся через 30 с, индекс не сохранится, и следующий запрос начнёт заново. Как часто такие классы встречаются в обычных проектах, не проверяли: в DolphinScheduler 13 файлов с `@ConfigurationProperties`, и там всё в порядке.

Не проверяли: само приложение (мерили запросы к jdtls, поведение окна прочитали в коде), переход по ключу из YAML отдельным замером, проект совсем без Spring, Gradle, Windows и Linux, `pnpm eval` и `language_smoke`.
