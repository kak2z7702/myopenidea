# Задачи

Crate: `ide-agent`. Один PR (PR 4), ветка от `upstream/main`, другие PR ждать не нужно. Код пишет gpt-6.2-astra, effort medium. Пуш и PR делает основная сессия после проверок.

Останавливаемся до правки, если в задаче 1.2 баг не воспроизвёлся: тогда записываем наблюдение в `agent-log.md` и возвращаем change на разбор.

## 1. Worktree и воспроизведение

- [x] 1.1 Создать worktree: `git worktree add --no-track -b fix/rollback-stops-subagents /Users/alex/GolandProjects/myopenidea/.worktrees/rollback-stops-subagents upstream/main`, в нём `pnpm install`. Проверка: `git -C <worktree> branch --show-current` → `fix/rollback-stops-subagents`, `git -C <worktree> branch -vv` → у ветки нет upstream.
- [x] 1.2 В приложении через `verify`, без правки. Проект — тестовый репозиторий `/tmp/subagents-demo`. Ход 1 запускает фонового субагента с командой на 3 минуты, ход 2 — короткий ответ, затем «Roll Back to Here» на ходе 2. Кадры `before-*.png` в `/tmp/subagents-pr4/`: Islands Light, Islands Dark, окно 820×700. Проверка: процесс `claude` сменился (`ps`), а карточка и фишка «работает», «Стоп» не помогает, смена агента отклоняется.

## 2. Тесты, которые падают до правки

- [x] 2.1 В `crates/ide-agent/src/tests.rs`, рядом с `forks_rollbacks_and_steering`, тест `a_rollback_stops_the_subagents_at_work`: два хода, субагент из первого работает, у него вложенный, открыт запрос разрешения, есть фоновая задача. После `rollback` второго хода обе карточки `Cancelled` с временем окончания, запрос отменён, `task.background` и `background_tasks` пусты, `prepare_handoff` не отказывает. Проверка: `cargo nextest run -p ide-agent a_rollback_stops_the_subagents` → падает, карточка `Running`.
- [x] 2.2 `a_rollback_to_a_new_session_stops_the_subagents_at_work`: то же с агентом без своего отката (`no_native_rollback`). Проверка: `cargo nextest run -p ide-agent a_rollback_to_a_new_session` → падает.
- [x] 2.3 Охранные тесты: карточка из отменённого хода не возвращается; закончивший субагент остаётся `Done` с ответом; у драйвера Codex работающий субагент остаётся `Running`; ошибка `_openidea/rollback` ничего не закрывает. Проверка: `cargo nextest run -p ide-agent rollback` → они зелёные, падают только 2.1 и 2.2.

## 3. Правка

- [x] 3.1 `lib.rs`: `settle_stopped_work` и вызов в первом пути `rollback` для `Driver::Claude` (решения 1 и 2). Проверка: `cargo nextest run -p ide-agent a_rollback_stops_the_subagents` → зелёный.
- [x] 3.2 `lib.rs`: вызов во втором пути `rollback`. Проверка: `cargo nextest run -p ide-agent a_rollback_to_a_new_session` → зелёный.
- [x] 3.3 Весь crate. Проверка: `cargo nextest run -p ide-agent` → зелёный, существующие тесты не правлены.

## 4. Проверка и коммит

- [x] 4.1 В приложении с правкой повторить 1.2, кадры `after-*.png` в тех же состояниях, темах и размерах. Проверка: карточка «остановлен», фишки нет, агента можно сменить.
- [x] 4.2 Соседние случаи: субагент запущен в отменённом ходе; открыт запрос разрешения; откат первого хода; откат без фоновой работы; следующее сообщение после отката. Если PR 1 уже в базе, ещё и субагент, разбуженный в отменённом ходе. Проверка: как в таблице `proposal.md`, следующий ход идёт обычно; приложение этого worktree остановлено.
- [x] 4.3 `cargo fmt --all --check`, `cargo clippy --workspace --all-targets -- -D warnings`, `cargo nextest run --workspace`, по одной. Проверка: без замечаний, тесты зелёные; если что-то падает, показать, что падает и на `upstream/main`.
- [x] 4.4 `pnpm gen:bindings`. Проверка: `git diff --stat -- src/bindings.ts` → пусто.
- [x] 4.5 Локальный коммит и описание PR 4 по скиллу `pr` в `agent-log.md`: причина, тесты «падают до, проходят после», кадры, прямо сказано, что команды Claude Code здесь не останавливаем. Проверка: `git branch --show-current` → `fix/rollback-stops-subagents`; `git status --short` → пусто; `git diff --stat upstream/main...HEAD` → только `crates/ide-agent`.

## 5. Закрытие, после слияния

- [x] 5.1 Сверить delta с итогом apply: в ней текущее поведение, без истории и внутренних имён. Проверка: `openspec validate rollback-stops-running-subagents --strict` → без ошибок.
- [x] 5.2 Перед архивом прогнать crate на `upstream/main` с этим PR. Проверка: `cargo nextest run -p ide-agent` → зелёный; `rg -n '\[ \]' tasks.md` → осталась только эта группа.

Итог 5.2: `cargo nextest run -p ide-agent --no-fail-fast` на `upstream/main` `624a706c5` (23.12.2026): `1056 tests run: 1056 passed, 6 skipped`.
