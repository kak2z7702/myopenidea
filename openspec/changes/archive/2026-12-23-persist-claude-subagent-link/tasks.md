# Задачи

Crate: `ide-agent`. Это PR 3 в `l0ng-ai/openidea`, один на весь change.

От чего ветвиться: PR 1 (#12230) и PR 4 (#12277) влиты, ветвимся от свежего `upstream/main`.

Пуш и PR делает основная сессия. Apply доводит ветку до локального коммита.

Останавливаемся только в одном случае: задача 1.3 показала, что Claude Code сам не продолжает субагента после сжатия и перезапуска.

## 1. Worktree и состояние до правки

- [x] 1.1 Создать worktree: `git worktree add --no-track -b fix/claude-subagent-link /Users/alex/GolandProjects/myopenidea/.worktrees/claude-subagent-link upstream/main`, в нём `pnpm install`. Записать в `agent-log.md` хеш базы. Проверка: `git -C <worktree> branch --show-current` → `fix/claude-subagent-link`, `git -C <worktree> branch -vv` → у ветки нет upstream.
- [x] 1.2 Сверить `design.md` с кодом PR 1: поиск по `task_id`, запись в `agent_ids`, обновление при `task_started`. Расхождения записать в `agent-log.md`. Проверка: `rg -n 'agent_ids' crates/ide-agent/src/native/claude/translate.rs` → запись есть в `task_started` и в результате `Agent`.
- [x] 1.3 В приложении через `verify`, сборка без правки: субагент отвечает, `/compact`, перезапуск приложения, основная сессия продолжает субагента командой, которой нужно разрешение. Кадры `before-*.png` в `/tmp/subagents-pr3/`: Islands Light, Islands Dark, окно 820×700. Проверка: Claude Code субагента продолжил, а карточка «готово», фишки нет, запрос без имени. Задачи этой сборки не удалять, они нужны в 4.3.

## 2. Тесты, которые падают до правки

- [x] 2.1 В `native/claude/tests.rs` `a_subagent_launched_before_a_compaction_is_known_to_a_new_process` через `Harness`: транскрипт, где запуск `Agent` стоит до `compact_boundary` с пустым `parentUuid`; `session/load` со связкой в `_meta.openidea.subagents`; затем от CLI `task_started` и `can_use_tool`. Ждём `subagent_update` в работе и `sessionId` запроса, равный субагенту. До `task_started` обновлений субагента нет. Проверка: `cargo nextest run -p ide-agent a_subagent_launched_before_a_compaction` → падает, запрос в основной сессии.
- [x] 2.2 `a_rollback_keeps_the_subagents_it_is_given`: после `_openidea/rollback` переданный субагент узнаётся, непереданный обновлений не даёт. Проверка: `cargo nextest run -p ide-agent a_rollback_keeps_the_subagents` → падает.
- [x] 2.3 `a_nested_subagent_is_known_to_a_new_process`: связка с родителем, обновление приходит в сессию родителя. Проверка: `cargo nextest run -p ide-agent a_nested_subagent_is_known` → падает.
- [x] 2.4 `task_started_reports_the_agent_id`: `_meta.openidea.agentId` в первом и в продолженном заходе. Проверка: `cargo nextest run -p ide-agent task_started_reports_the_agent_id` → падает.
- [x] 2.5 В `tests.rs` crate сквозной тест задачи `subagent_links_survive_a_restart`: `subagent_update` с `agentId`, сохранение, новый менеджер, в `session_open_params` у `session/load` есть связка. Отдельно (`subagent_links_survive_a_restart_from_the_sidecar`): сохранён только соседний файл `.subagents`. Проверка: `cargo nextest run -p ide-agent subagent_links_survive_a_restart` → падает.

## 3. Правка

- [x] 3.1 `conversation.rs`: поле `agent_id` в `Subagent` и `SavedSubagent`, чтение из `_meta`, `agent_links(len)`, очистка в `archive_session`. Тесты рядом: связки только до `len`, вложенный с удалённым родителем не попадает, после `archive_session` список пуст, `_meta` не меняет статус и время карточки. Проверка: `cargo nextest run -p ide-agent conversation` → зелёные.
- [x] 3.2 `translate.rs`: `agentId` в обновлениях, занесение связок закрытыми записями, приоритет сохранённой связки (решения 2–4). Проверка: `cargo nextest run -p ide-agent task_started_reports_the_agent_id` → зелёный.
- [x] 3.3 `native/claude/mod.rs`: чтение `_meta.openidea.subagents` в `add_session` до запуска процесса и в `rollback`. Проверка: тесты 2.1–2.3 → зелёные.
- [x] 3.4 `lib.rs`: передача связок в `session/load` (кроме импорта) и в оба вызова `_openidea/rollback`. Проверка: `cargo nextest run -p ide-agent subagent_links_survive_a_restart` → зелёный.
- [x] 3.5 Тесты на данные и соседние пути: файл без поля открывается с теми же карточками; неизвестное поле внутри `subagents` чтению не мешает; ветка задачи передаёт только оставшихся субагентов; импорт связок не передаёт, а из воспроизведения сохраняет. Проверка: `cargo nextest run -p ide-agent` → весь crate зелёный, тесты PR 1 не правлены.

## 4. Проверка и коммит

- [x] 4.1 В приложении с правкой: сценарий из 1.3 на новой задаче, кадры `after-*.png` в тех же размерах и темах. Проверка: карточка «работает», фишка есть, запрос назван именем субагента и ждёт ответа, после завершения новый ответ.
- [x] 4.2 Соседние сценарии: `/compact` и выгрузка по простою (5 минут); откат последнего хода и продолжение более раннего субагента; откат хода, где субагент запущен; ветвление задачи и продолжение субагента в копии. Проверка: первые два узнаются, в третьем карточки и фишки нет. Результат ветвления записать в `agent-log.md` и поправить решение 7, если Claude Code ведёт себя иначе.
- [x] 4.3 Данные прошлой версии. Открыть новой сборкой задачи из 1.3. Затем собрать базу в этом же worktree (правку снять патчем: `git apply -R`, без stash и checkout) и открыть ею задачи из 4.1. Каталог данных у сборок одного worktree общий. Вернуться на ветку. Проверка: в обе стороны лента, карточки и переписка на месте; `git branch --show-current` → `fix/claude-subagent-link`; приложение этого worktree остановлено.
- [x] 4.4 `cargo fmt --all --check`, `cargo clippy --workspace --all-targets -- -D warnings`, `cargo nextest run --workspace`, по одной. Проверка: без замечаний, тесты зелёные; если что-то падает, показать, что падает и на базе или проходит отдельным прогоном с правкой и без.
- [x] 4.5 `pnpm gen:bindings`. Проверка: `git diff --stat -- src/bindings.ts` → пусто.
- [x] 4.6 Локальный коммит и описание PR 3 по скиллу `pr` в `agent-log.md`: причина, тесты «падают до, проходят после», кадры, проверка данных прошлой версии. Проверка: `git status --short` → пусто; `git diff --stat <база>` → только `crates/ide-agent`.
- [x] 4.7 `git fetch upstream main`; если после базы менялся `crates/ide-agent`, `git rebase upstream/main` и повторить проверки на итоговом коммите. Проверка: `git log --oneline upstream/main..` → только коммиты PR 3, `git log <база>..upstream/main -- crates/ide-agent` → пусто после ребейза или без него.

## 5. Закрытие, после слияния PR 3

- [ ] 5.1 Архивировать после `agents-always-show-subagents`: там requirement «Запрос разрешения от дочернего агента» с оговоркой «контекст с его запуска не сжимался». Добавить в эту delta его MODIFIED без оговорки. Проверка: `openspec validate persist-claude-subagent-link --strict` → без ошибок, `rg -n 'не сжимался' openspec/specs` после архива → пусто.
- [x] 5.2 Сверить delta с итогом, истории в ней нет. Проверка: `cargo nextest run -p ide-agent` на `upstream/main` с PR 3 → зелёный; `rg -n '\[ \]' tasks.md` → осталась только эта группа.

Итог 5.2: `cargo nextest run -p ide-agent --no-fail-fast` на `upstream/main` `624a706c5` (23.12.2026): `1056 tests run: 1056 passed, 6 skipped`.

Почему 5.1 не закрыта: change архивировали раньше `agents-always-show-subagents`, его PR #12267 ещё открыт. Requirement «Запрос разрешения от дочернего агента» в `openspec/specs` пока нет, и MODIFIED на него сделать нельзя. Оговорку «контекст с его запуска не сжимался» нужно убрать в delta самого `agents-always-show-subagents` перед его архивом: там она стоит в двух сценариях, про перезапуск IDE и про простой.
