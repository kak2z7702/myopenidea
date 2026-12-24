# Задачи

Crate части 1: `ide-agent`. Часть 2 — только фронтенд. Группы 1–4 относятся к PR 1, группы 5–8 — к PR 2, группа 9 общая.

Apply идёт подряд, ответов пользователя не ждёт. Пуш веток в форк и PR делает основная сессия после проверок: агент apply останавливается на локальном коммите и пишет, что готово. Основной checkout и чужие worktree не трогаем. Команды с `cargo` и `pnpm` запускаем в worktree группы, тяжёлые сборки — по одной.

Если наблюдение расходится с `design.md`, записываем его в `agent-log.md`. Правила из design при этом меняем, только если тест на снятом потоке показал, что они неверны.

## 1. PR 1: worktree, фикстуры, состояние до фикса

- [x] 1.1 Создать worktree: `git worktree add --no-track -b fix/claude-resumed-subagents /Users/alex/GolandProjects/myopenidea/.worktrees/claude-resumed-subagents upstream/main`, в нём `pnpm install`. Проверка: `git -C <worktree> branch --show-current` → `fix/claude-resumed-subagents`, `git -C <worktree> branch -vv` → у ветки нет upstream.
- [x] 1.2 Собрать фикстуры в `crates/ide-agent/tests/fixtures/claude/`: `resumed_twice.jsonl` из `/tmp/subagents-research/wave2/run-twice`, `resumed_parallel.jsonl` из `wave2/run-parallel2`, `resumed_itself.jsonl` из `wave3/self`, `resumed_permission.jsonl` из `wave3/perm`. По сообщению CLI на строку. Оставить `assistant`, `user`, `control_request` и system-события `task_started`, `task_notification`, `background_tasks_changed`. Убрать `uuid`, `session_id`, `written_at`, `timestamp`, `usage`, `output_file`, `report_message_uuids`, `signature`, тексты основной сессии заменить короткими английскими. Если каталога в `/tmp` уже нет, снять заново скриптом по описанию в `research.md`. Проверка: `rg -n '/Users|/private|alex|session_id|signature|\bsk-|@' <четыре файла>` → пусто; `rg -c task_started <файл>` → в каждом не меньше двух.
- [x] 1.3 Скриншоты «до» на коде `upstream/main` через скилл `verify` из этого worktree: г1 во время второго захода (Islands Light, Islands Dark, окно 820×700), запрос разрешения от разбуженного субагента, то же после перезапуска, карточка после перезапуска посреди захода. Складывать в `/tmp/subagents-pr1/`, в репо не класть. Проверка: файлы `before-*.png` есть, на г1 карточка «готово» и фишки нет.

## 2. PR 1: тесты, которые падают до фикса

- [x] 2.1 В `native/claude/tests.rs` помощник, который читает фикстуру построчно, отдаёт строки `Translator::on_message`, а обновления применяет к `Conversation`, чтобы проверять саму карточку. Тест `a_resumed_subagent_works_again_and_shows_its_new_answer` на `resumed_twice`: после каждого `task_started` карточка `Running`, в конце `Done` с ответом «three», карточка одна. Проверка: `cargo nextest run -p ide-agent a_resumed_subagent_works_again` → падает на первом продолжении.
- [x] 2.2 `subagents_resumed_together_finish_on_their_own` на `resumed_parallel`: B закрывается раньше A, у каждого свой ответ. Проверка: `cargo nextest run -p ide-agent subagents_resumed_together` → падает.
- [x] 2.3 `a_subagent_that_resumes_itself_works_again` на `resumed_itself`: «waiting», затем снова `Running`, затем «finished». Проверка: `cargo nextest run -p ide-agent a_subagent_that_resumes_itself` → падает.
- [x] 2.4 `a_report_of_another_run_leaves_the_current_one`: во время второго захода приходят итог с чужим `run_id`, итог без `run_id` с чужим `tool_use_id` и `stopped` без обоих полей. Карточка остаётся `Running`. Итог текущего захода без `run_id` её закрывает, `completed` без обоих полей тоже. Проверка: `cargo nextest run -p ide-agent a_report_of_another_run` → падает.
- [x] 2.5 `a_resumed_subagent_waits_for_permission`: запрос после `task_started`; запрос до `task_started`; два запроса, ответ на один. Карточка `NeedsInput`, пока открыт хотя бы один. Проверка: `cargo nextest run -p ide-agent a_resumed_subagent_waits_for_permission` → падает.
- [x] 2.6 `a_reloaded_session_knows_its_subagents` через `Harness`: транскрипт с `Agent` (`toolUseResult.agentId`), `session/load`, затем от CLI `task_started` и `can_use_tool`. `sessionId` запроса — сессия субагента. Два варианта запуска: `completed` и `async_launched`. Проверка: `cargo nextest run -p ide-agent a_reloaded_session_knows_its_subagents` → падает, запрос приходит в основную сессию.
- [x] 2.7 В `conversation.rs` тест `a_resumed_subagent_starts_a_new_message`: два ответа только текстом дают две записи в ленте субагента. Проверка: `cargo nextest run -p ide-agent a_resumed_subagent_starts_a_new_message` → падает, запись одна.
- [x] 2.8 Охранные тесты, зелёные до и после: воспроизведение истории без `task_started` не открывает закрытых субагентов; второй `session_message` заменяет ответ на карточке; `settle` останавливает снова работающего субагента, после завершения `ended_ms` новый, `started_ms` прежний. Проверка: `cargo nextest run -p ide-agent` → падают только тесты 2.1–2.7.

## 3. PR 1: фикс

- [x] 3.1 `translate.rs`: поиск субагента по `tool_use_id`, затем по `task_id`; признаки захода в `Child`; открытие захода в `task_started`; сверка захода в `task_notification` (решения 1–3). Проверка: `cargo nextest run -p ide-agent resumed report_of_another_run` → тесты 2.1–2.4 зелёные.
- [x] 3.2 `translate.rs`: счётчик открытых запросов, `child_state` через `&mut self` (решение 5). Проверка: `cargo nextest run -p ide-agent a_resumed_subagent_waits_for_permission` → зелёный.
- [x] 3.3 `translate.rs`: связка из `toolUseResult.agentId` для `completed` и `async_launched` (решение 4). Проверка: `cargo nextest run -p ide-agent a_reloaded_session_knows_its_subagents` → зелёный.
- [x] 3.4 `timeline.rs` и `conversation.rs`: `seal()` ленты субагента при возобновлении (решение 8). Проверка: `cargo nextest run -p ide-agent a_resumed_subagent_starts_a_new_message` → зелёный.
- [x] 3.5 Весь crate. Проверка: `cargo nextest run -p ide-agent` → всё зелёное, включая `replay_subagent` и `tool_calls_plans_and_subagents` без правок в них.

## 4. PR 1: проверка и коммит

- [x] 4.1 В приложении через `verify`, пересобранном с фиксом. Те же кадры, что в 1.3, как `after-*.png`. Проверка: г1 и г2 — фишка есть, карточка «работает», потом новый ответ; запрос назван именем субагента, фишка ждёт ответа; после перезапуска и после выгрузки по простою (5 минут) запрос не отменяется сам; перезапуск посреди захода даёт «остановлен».
- [x] 4.2 В приложении остальное: кнопка «Стоп» у разбуженного субагента; субагент, который ждёт свою фоновую команду и продолжает сам; сценарии а, б, в из `research.md`. Проверка: «Стоп» даёт «остановлен» и убирает фишку, самостоятельное продолжение возвращает фишку, а–в как в `research.md`. Приложение этого worktree остановлено.
- [x] 4.3 Формат и линт: `cargo fmt --all --check`, `cargo clippy --workspace --all-targets -- -D warnings`. Проверка: оба без замечаний.
- [x] 4.4 Тесты: `cargo nextest run --workspace`. Проверка: зелёные; если что-то падает, показать, что оно падает и на `upstream/main`.
- [x] 4.5 IPC не изменился: `pnpm gen:bindings`. Проверка: `git diff --stat -- src/bindings.ts` → пусто.
- [x] 4.6 Локальный коммит и описание PR 1 по скиллу `pr` в `agent-log.md`: причина, тесты «падают до, проходят после», пути к скриншотам. Issue #9874 этот PR не закрывает. Проверка: `git branch --show-current` → `fix/claude-resumed-subagents`; `git status --short` → пусто; `git diff --stat upstream/main...HEAD` (от общей базы: upstream/main успел уйти вперёд) → только `crates/ide-agent`.

## 5. PR 2: worktree, состояние до правки

Группы 5–8 сделаны, но не приняты: #12267 закрыт без слияния 24.12.2026. Отметки ниже значат, что работа выполнена в ветке `feat/finished-subagents-list`. В `upstream/main` её нет.

Начинаем, когда группы 1–4 закончены. Слияния PR 1 не ждём.

- [x] 5.1 Создать worktree: `git worktree add --no-track -b feat/finished-subagents-list /Users/alex/GolandProjects/myopenidea/.worktrees/finished-subagents-list upstream/main`, в нём `pnpm install`. Проверка: `git -C <worktree> branch --show-current` → `feat/finished-subagents-list`, `git -C <worktree> branch -vv` → у ветки нет upstream.
- [x] 5.2 Спека Playwright `e2e/agentFinishedSubagents.spec.ts` с задачей: готовый, остановленный и упавший субагенты и один работающий, одно описание длинное. Заготовка — `openTask` из `e2e/agentStatusFit.spec.ts`. Снять «до»: Islands Light, Islands Dark, узкое окно, в `/tmp/subagents-pr2/`. Проверка: `pnpm e2e e2e/agentFinishedSubagents.spec.ts` → задача открывается; файлы `before-*.png` есть, на них только фишка работающего.

## 6. PR 2: список и чип

- [x] 6.1 `src/features/agents/model.ts`: выборка неактивных субагентов с порядком из решения 13, тест в `model.test.ts` (создать, если его нет): статусы, порядок, пустой `endedMs`, повторно закончивший. Проверка: `pnpm vitest run src/features/agents/model.test.ts` → сначала падает, после правки зелёный.
- [x] 6.2 `src/features/agents/session/FinishedSubagents.tsx`: `FinishedSubagentList` и `FinishedSubagents` (решения 11–14, 18), стили в `Session.module.css` только на токенах. Экспортировать `SubagentStatusIcon`. Тест `FinishedSubagents.test.tsx`: число, свёрнут по умолчанию, `aria-expanded`, порядок, описание и тип, строка без описания, нажатие отдаёт id. Проверка: `pnpm vitest run src/features/agents/session/FinishedSubagents.test.tsx` → зелёный.
- [x] 6.3 Строка «Subagents · {count} finished» и остальные новые тексты в `text/en.json` и `text/zh.json`. Проверка: `pnpm vitest run src/platform/locales/textCatalog.test.ts src/platform/i18n.test.ts` → зелёные.
- [x] 6.4 Подключить в `ActivityBar`: после `WorkingSubagents`, учесть в `hasAnything`, на телефоне не показывать, поправить комментарий к компоненту. Проверка: `pnpm e2e e2e/agentFinishedSubagents.spec.ts` → чип с числом 3 и фишка работающего видны вместе; без неактивных чипа нет.

## 7. PR 2: фокус, возврат и действие

- [x] 7.1 Раскрытость и последняя открытая строка в `SessionEditor` (решение 16). Проверка: сценарий в той же спеке e2e — открыть строку с клавиатуры, «Назад» → список раскрыт, фокус на этой строке.
- [x] 7.2 Фокус, когда строка пропала (решение 15). Проверка: сценарий e2e — статус записи меняется на `running` → число меньше, фишка появилась, фокус на чипе; у последней строки → фокус в поле ввода.
- [x] 7.3 Действие `agents.showFinishedSubagents` (решение 17), название в `locales/en.json` и `locales/zh.json`. Проверка: `pnpm vitest run src/platform/locales` → зелёный; сценарий e2e — действие раскрывает список и ставит фокус на первую строку, без неактивных оно недоступно.
- [x] 7.4 Документация: абзац про чип в разделе «Work with a task» `docs/en/guide/agents.mdx` и такой же в `docs/zh/guide/agents.mdx`. Проверка: `git diff --stat -- docs` → изменены обе страницы.

## 8. PR 2: проверка и коммит

- [x] 8.1 Проверки фронтенда по одной: `pnpm typecheck`, `pnpm lint`, `pnpm format:check`, `pnpm knip`, `pnpm test`, `pnpm build`. Проверка: все без ошибок.
- [x] 8.2 E2E фичи и соседей: `pnpm e2e e2e/agentFinishedSubagents.spec.ts e2e/agentStatusFit.spec.ts e2e/agentComposerClick.spec.ts e2e/agentFocusInput.spec.ts e2e/agentRecordedChanges.spec.ts`. Проверка: зелёные.
- [x] 8.3 Кадры «после» в тех же состояниях и размерах, что в 5.2: чип свёрнут и раскрыт, Islands Light и Islands Dark, узкое окно, больше 10 строк с прокруткой, китайский язык, искусственно длинная подпись. Проверка: файлы `after-*.png` есть; ничего не выходит за край, время в строке видно целиком.
- [x] 8.4 В приложении через `verify` на живой задаче Claude: два субагента закончили, открыть обоих из списка с клавиатуры, записать экран или серию кадров. Проверка: запись есть, фокус виден на каждом шаге; приложение этого worktree остановлено.
- [x] 8.5 Локальный коммит. Описание PR 2 из черновика в `proposal.md` с настоящими результатами — в `agent-log.md`, строка `Refs #9874`, без `Closes`. Проверка: `git branch --show-current` → `feat/finished-subagents-list`; `git status --short` → пусто; в описании не осталось мест в угловых скобках, кроме вложений, которые добавляет основная сессия.

## 9. Закрытие

- [x] 9.1 Сверить `specs/agent-subagent-sessions/spec.md` с итогом и ревью: требования про список завершённых убраны, оговорка про сжатие контекста снята, истории в MODIFIED нет. Проверка: `openspec validate agents-always-show-subagents --strict` → без ошибок.
- [x] 9.2 Прогнать crate части 1 на `upstream/main` с влитым #12230. Проверка: `cargo nextest run -p ide-agent --no-fail-fast` на `624a706c5` (23.12.2026) → `1056 tests run: 1056 passed, 6 skipped`. 24.12.2026 прогон не повторяли.
