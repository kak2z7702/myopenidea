# Не убивать ядро notebook, когда ячейка вывела больше 10 000 сообщений или 32 МиБ

Тип — стабильность. Severity по ревью — medium.

## Проблема

Нашли при статическом ревью снимка `main`. Путь по коду подтверждён. Пример с tqdm взят из типичного поведения ipykernel, сами не воспроизводили.

1. Пользователь запускает долгий цикл обучения с прогресс-баром `tqdm` или печатает строку на каждый шаг. Каждое обновление — отдельное сообщение `stream` (или обновление `display_data`) в канале iopub.
2. `Session::run` для каждого кадра этого запроса вызывает `budget.add(frame.bytes)?` (`crates/ide-notebook/src/kernel/transport.rs:558`). Бюджет считает все кадры запроса, включая статусные (`transport.rs:687-700`). Лимиты: `MAX_OUTPUT_BYTES = 32 MiB`, `MAX_OUTPUT_MESSAGES = 10_000` (`transport.rs:26-27`).
3. После 10 000 кадров или 32 МиБ `budget.add` возвращает ошибку «kernel output exceeded 32 MiB or 10000 messages; execution stopped».
4. Цикл супервизора видит ошибку не про отмену, считает её фатальной и выходит из цикла (`transport.rs:766-772`). Дальше сессия завершается и процесс ядра останавливается.
5. Здесь расходится: лимит, который должен защищать IDE от потока вывода, уничтожает состояние ядра пользователя: все переменные, загруженные данные, модель посреди обучения. Jupyter и другие IDE в такой ситуации оставляют ядро и перестают показывать или обрезают вывод.

Где именно проблема: превышение лимита вывода обрабатывается как фатальная ошибка транспорта.

## Что меняем

- При превышении бюджета перестаём пересылать вывод этого выполнения: отправляем один маркер «вывод обрезан», но продолжаем читать кадры до reply и idle, ядро не трогаем.
- В лимит сообщений считаем только пересылаемые кадры вывода, а не статусные и служебные.
- Если жёсткий предел всё же нужен, прерываем выполнение (interrupt), а не убиваем процесс.

## Не меняется

- Сами значения лимитов (32 МиБ, 10 000 сообщений) — если не решим иначе.
- Поведение при реальной смерти ядра, ошибках транспорта и при Stop.

## Критерий проверки

Тест в `crates/ide-notebook/tests/kernel_runtime.rs`: выполняем `for i in range(12000): print(i, flush=True)` с небольшими паузами. Проверяем, что выполнение завершилось, вывод обрезан, а следующая ячейка читает переменную, определённую до этого.

## Открытые вопросы

- Какой маркер показываем пользователю и нужен ли для него новый текст в каталоге переводов? Это видимое изменение, нужен ваш выбор.
- Если ядро продолжает спамить после обрезки, мы всё равно читаем и выбрасываем кадры. Нужен ли второй, более высокий предел, после которого делаем interrupt? Навскидку да, но не проверяли, как это делает JupyterLab.
- Сценарий с tqdm не воспроизводили, частоту сообщений от tqdm не замеряли.

## Текст для GitHub issue

Title: Notebook: a cell that prints more than 10,000 messages or 32 MiB kills the kernel and loses its state

**Summary**

The per-execution output budget (`MAX_OUTPUT_BYTES = 32 MiB`, `MAX_OUTPUT_MESSAGES = 10_000`) returns an error that the kernel supervisor treats as fatal, so the kernel process is shut down. A long loop with a progress bar or per-step prints loses all kernel state (variables, loaded data, a model in training). Code path confirmed by static review; the tqdm scenario is based on typical ipykernel behaviour and was not reproduced.

**Mechanism**

1. A cell runs a long loop that prints a line or updates a `tqdm` bar per step; each update is a separate iopub message.
2. `Session::run` calls `budget.add(frame.bytes)?` for every frame of the request (`crates/ide-notebook/src/kernel/transport.rs:558`); the budget counts all frames, status messages included (`transport.rs:687-700`); limits at `transport.rs:26-27`.
3. After 10,000 frames or 32 MiB, `budget.add` returns "kernel output exceeded 32 MiB or 10000 messages; execution stopped".
4. The supervisor treats any non-cancel error as fatal and breaks (`transport.rs:766-772`); the session is shut down and the kernel process stops.

**Expected vs actual**

- Expected: the IDE stops showing (or truncates) the output, the execution finishes, the kernel keeps its state.
- Actual: the kernel is killed.

**Proposed fix**

On budget overflow, stop forwarding outputs for that execution (send one "output truncated" marker) but keep draining frames until reply + idle and keep the kernel. Count only forwarded output frames toward the message limit. If a hard limit is still wanted, interrupt the execution instead of killing the process.

**How to verify**

Kernel runtime test in `crates/ide-notebook/tests/kernel_runtime.rs`: run `for i in range(12000): print(i, flush=True)` with small sleeps, assert the execution finishes, outputs are truncated, and a following cell reads a variable defined earlier.

## Решение

- Решение: берём с поправкой, ждёт подтверждения мейнтейнера (needs-decision: меняется видимое поведение и судьба выполняющегося кода)
- Приоритет: P0, сложность M
- Что поправить в proposal перед apply:
  - `budget.add(frame.bytes)?` учитывает все кадры с совпадающим parent ID, включая служебные; при превышении 32 МиБ или 10 000 сообщений возвращается `Unavailable`, и супервизор делает `shutdown`. У удалённого ядра `transport/remote.rs:383` отправляет удаление ядра. Описать это как потерю вычислительного состояния пользователя (файл notebook автоматически не уничтожается).
  - Отдельные ограничения: одно сообщение 8 МиБ и очередь 16 МиБ иногда срабатывают раньше бюджета. Отключать их нельзя, независимую защиту транспортной очереди оставить.
  - Нужен один локализованный маркер обрезки (`en.json`, `zh.json`), чтение служебных сообщений дальше, Stop/Interrupt сохранить. Второй автоматический порог interrupt не вводить без отдельного обоснования.
  - Риск средний.
- Порядок и зависимости: срочно, в первой очереди вместе с redirect-проверкой. Файлы: `ide-notebook/src/kernel/{transport.rs,transport_tests.rs}`, `tests/kernel_runtime.rs`, при UI-маркере `session.ts`. С `review-data-notebook-edit-full-snapshot` сначала согласовать семантику версий и обрезки; Rust-части параллельно.
- Не проверено: частота сообщений `tqdm`; сценарий с 12 000 `print`; поведение других IDE.

### Принятое решение

- Вариант: обрезать вывод и продолжать читать служебные сообщения до idle, ядро не убивать.
- Почему: сохраняет вычисление и состояние сессии; interrupt прерывает полезные вычисления, завершение ядра теряет всё.
- Что подтвердить мейнтейнеру: вид и текст маркера обрезки и то, что бесконечный вывод по-прежнему нагружает транспорт (его ограничивает независимая защита очереди).
