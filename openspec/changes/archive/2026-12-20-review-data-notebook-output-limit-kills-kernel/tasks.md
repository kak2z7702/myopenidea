Rust-часть в crates `ide-notebook` и `ide-host`, фронтенд в `src/features/notebook`. Тесты с реальным ядром требуют `OPENIDEA_TEST_PYTHON` (абсолютный путь к Python с ipykernel); без него они не запускаются, это ожидаемо.

## 1. Тесты, которые падают до фикса

- [x] 1.1 Переписать `output_budget_stops_at_byte_or_message_boundary_without_wrapping` в `crates/ide-notebook/src/kernel/transport_tests.rs` под решения по кадрам: не-вывод (`status`, `execute_reply`) не расходует бюджет и всегда `Forward`; на 10 001-м сообщении и на превышении 32 МиБ первый кадр даёт `Truncated`, следующие `Drop`; `error` всегда `Forward`; `usize::MAX` не переполняет. Проверка: `cargo nextest run -p ide-notebook -E 'test(output_budget)'` → падает (не компилируется до 2.1, это ожидаемо).
- [x] 1.2 Тест в `crates/ide-notebook/tests/kernel_runtime.rs` (ignored, реальное ядро): определить `kept = 42`, затем `for i in range(12000): print(i, flush=True)` с небольшими паузами. Ожидание: результат `ok`, ровно один вывод `output_truncated`, потоковых выводов не больше предела, следующая ячейка читает `kept`, состояние ядра не `dead`. Проверка: `OPENIDEA_TEST_PYTHON=<python> cargo test -p ide-notebook --test kernel_runtime -- --ignored output_limit` → до фикса падает на ошибке «kernel output exceeded».
- [x] 1.3 Второй тест там же по байтам: семь `display` по 5 МиБ (каждый меньше предела сообщения 8 МиБ, вместе больше 32 МиБ). Ожидание то же. Проверка: та же команда → до фикса падает.
- [x] 1.4 Тест в `crates/ide-host/src/notebook.rs`: `commit_output` с `output_truncated` не меняет версию и ячейки и отдаёт событие. Проверка: `cargo nextest run -p ide-host -E 'test(output_truncated)'` → проходит уже сейчас, фиксирует, что маркер не пишется в документ.
- [x] 1.5 Тест в `src/features/notebook/session.test.ts`: событие `output_truncated` кладёт ячейку в `session.truncated`, событие `iopub.status.busy` той же ячейки убирает её, маркер читается и при переполнении буфера (больше 256 событий подряд). Проверка: `pnpm vitest run src/features/notebook/session.test.ts` → падает.

Точка остановки: убедиться, что 1.2, 1.3 и 1.5 падают по нужной причине, а не из-за окружения.

## 2. Бюджет и обработка кадра (crate ide-notebook)

- [x] 2.1 Заменить `Budget::add` на метод, возвращающий `Forward`, `Truncated` или `Drop`; считать только кадры iopub с типом из `is_output`, кроме `error`. Проверка: `cargo nextest run -p ide-notebook -E 'test(output_budget)'` → проходит.
- [x] 2.2 В `Session::run` убрать `budget.add(..)?`, вызывать `completion.observe` и `timing` для всех кадров запроса, а пересылку вывода делать по решению бюджета; на `Truncated` один раз отправить `KernelOutput { kind: "output_truncated", content: {"reason": …}, msg_id }`. Проверка: `cargo nextest run -p ide-notebook` → без ошибок.
- [x] 2.3 Поправить комментарий в `supervise` про «overflow»: фатальны только пределы транспорта (8 МиБ на сообщение, очередь 16 МиБ). Проверка: чтение diff, `grep -n "overflow" crates/ide-notebook/src/kernel/transport.rs` без устаревших упоминаний бюджета.
- [x] 2.4 Прогнать тесты с реальным ядром: 1.2, 1.3 и существующий `process_death_and_output_overflow_fail_explicitly_and_can_restart` (9 МиБ в одном сообщении всё ещё ошибка). Проверка: `OPENIDEA_TEST_PYTHON=<python> cargo test -p ide-notebook --test kernel_runtime -- --ignored` → проходят все.
- [x] 2.5 `cargo nextest run -p ide-host` → без ошибок.

## 3. Маркер во фронтенде

- [x] 3.1 `NotebookSession.truncated` и его обновление в `channel.onmessage` до буфера, сброс по `iopub.status.busy` той же ячейки (`src/features/notebook/session.ts`). Проверка: `pnpm vitest run src/features/notebook/session.test.ts` → 1.5 проходит.
- [x] 3.2 В `NotebookEditor.tsx` после `CellOutputs` рисовать `<p className={styles.notice}>` с текстом из каталога, когда ячейка в `session.truncated`. Проверка: `pnpm vitest run src/features/notebook` → тест рендера «маркер есть для обрезанной ячейки, нет для другой, нет после повторного запуска» проходит.
- [x] 3.3 Добавить строку в `src/platform/locales/text/en.json` и `zh.json` (тексты в design.md). Проверка: `pnpm vitest run src/platform/locales/textCatalog.test.ts src/platform/i18n.test.ts` → проходят.
- [x] 3.4 `pnpm typecheck`, `pnpm lint`, `pnpm format:check` → без ошибок. `pnpm gen:bindings` не нужен: IPC-типы не менялись; `git diff --stat src/bindings.ts` → пусто.

## 4. Документация

- [x] 4.1 В разделе «Outputs» `docs/en/guide/notebook.mdx` и `docs/zh/guide/notebook.mdx` описать лимит (32 МиБ и 10 000 сообщений на выполнение), маркер обрезки и то, что ядро и переменные остаются. Проверка: `npx mint broken-links` в `docs/` → без ошибок.

## 5. Проверка

- [x] 5.1 Один раз в конце: `cargo fmt --all`, затем `cargo clippy -p ide-notebook -p ide-host --all-targets -- -D warnings` → без предупреждений.
- [x] 5.2 В приложении (`.agents/skills/verify`): ячейка с `print` в цикле на сто тысяч шагов, затем `print(kept)`. Проверка: маркер виден в Islands Light и Islands Dark и на узком окне, длинный текст маркера не ломает строку, ядро не перезапускалось, скриншоты приложены к PR.
- [x] 5.3 В приложении: Interrupt во время потока и после обрезки. Проверка: ячейка остановлена, переменные на месте.
- [x] 5.4 `pnpm e2e` для notebook, если есть спека; иначе записать, что её нет. Проверка: команда проходит или в отчёте указано, что спеки нет.

Точка остановки: показать пользователю diff по файлам, вывод тестов с реальным ядром, скриншоты и ответы на открытые вопросы из design.md. Дальше PR с пометкой `needs-decision` только по решению мейнтейнера.

## 6. Завершение

- [x] 6.1 Сверить `specs/notebook-output-limit/spec.md` с итогом: поведение маркера, traceback после обрезки, Stop и Interrupt. Проверка: `openspec validate review-data-notebook-output-limit-kills-kernel` → valid.
- [x] 6.2 Убрать из deltas историю («было → стало»), имена changes, пути и числа. Проверка: `grep -rn "было\|раньше\|прежн\|\.rs\|32 МиБ" openspec/changes/review-data-notebook-output-limit-kills-kernel/specs` → пусто.
- [x] 6.3 Перед archive в tasks.md нет `[ ]`. Проверка: `grep -n "\[ \]" openspec/changes/review-data-notebook-output-limit-kills-kernel/tasks.md` → пусто.
