# Задачи

Crate: `ide-agent`. Один PR (PR 6), ветка от `upstream/main`, другие PR ждать не нужно. Код пишет gpt-6.2-astra, effort medium. Пуш и PR делает основная сессия после проверок.

Нужен вход в Codex на этой машине. Если входа нет, воспроизвести нельзя: записываем это в `agent-log.md` и останавливаемся.

Останавливаемся до правки, если баг не воспроизвёлся в 1.2 или Codex не прерывает дочерний тред в 1.3. Наблюдение записываем в `agent-log.md` и возвращаем change на разбор. Чужие процессы `codex` и `claude` не трогаем.

## 1. Worktree и воспроизведение

- [x] 1.1 Создать worktree: `git worktree add --no-track -b fix/codex-rollback-child-threads /Users/alex/GolandProjects/myopenidea/.worktrees/codex-rollback-child-threads upstream/main`, в нём `pnpm install`. Проверка: `git -C <worktree> branch --show-current` → `fix/codex-rollback-child-threads`, `git -C <worktree> branch -vv` → у ветки нет upstream.
- [x] 1.2 В приложении через `verify`, без правки, проект — отдельный тестовый репозиторий `/tmp/codex-demo`, задача Codex. Ход 1 — короткий ответ. Ход 2: «запусти субагента и не жди его; он 12 раз с паузой 10 секунд дописывает строку в `child.txt` и пишет сообщение», основной ход заканчивается. Затем «Roll Back to Here» на ходе 2. Кадры `before-*.png` в `/tmp/subagents-pr6/`: Islands Light, Islands Dark, окно 820×700. Проверка: после отката `child.txt` растёт, сообщения субагента в основной ленте; версия Codex и метод отката (`thread/rollback` или `thread/revert`) записаны в `agent-log.md`.
- [x] 1.3 Там же, отдельные задачи: «Стоп» на карточке работающего субагента; субагент из хода 1 при откате хода 2; субагент ждёт разрешения во время отката. Проверка: в `agent-log.md` записано, остановился ли субагент по «Стоп», разбудило ли это основной тред, работает ли субагент из хода 1, что стало с запросом.

## 2. Тесты, которые падают до правки

- [x] 2.1 В `native/codex/tests.rs` тест `a_rollback_interrupts_the_subagents_it_drops`: поддельный Codex с основным тредом, двумя дочерними и одним вложенным, у всех идёт ход. `_openidea/rollback` с одним дочерним в `_meta.openidea.droppedSubagents`. Ждём `turn/interrupt` для него и вложенного, `thread/backgroundTerminals/clean` для обоих и только потом `thread/rollback`. Второй дочерний не прерван. Проверка: `cargo nextest run -p ide-agent a_rollback_interrupts_the_subagents` → падает, прерываний нет.
- [x] 2.2 Там же `a_rollback_fails_while_a_dropped_subagent_works_on`: `turn/completed` не приходит, ответ — ошибка, `thread/rollback` не отправлен. Проверка: `cargo nextest run -p ide-agent a_rollback_fails_while_a_dropped` → падает.
- [x] 2.3 В `tests.rs` crate тест `a_dropped_subagent_no_longer_reaches_the_task`, провайдер `codex`: субагент с вложенным из отменённого хода и открытым запросом. После `rollback` запрос отменён; текст, `subagent_update`, `usage_update` и `session_info_update` от них ленту, расход и название задачи не меняют; новый запрос разрешения сразу отменён. Проверка: `cargo nextest run -p ide-agent a_dropped_subagent_no_longer` → падает, текст в основной ленте.
- [x] 2.4 Охранные тесты: сообщения субагента из оставшегося хода идут в его переписку; в запросе отката его id нет; ошибка отката субагентов в `dropped` не заносит. Проверка: `cargo nextest run -p ide-agent rollback` → охранные зелёные, падают только 2.1 и 2.2 (2.3 этот фильтр не захватывает).

## 3. Правка

- [x] 3.1 `native/codex/mod.rs`: чтение `droppedSubagents`, остановка, ожидание, терминалы (решение 2). Проверка: `cargo nextest run -p ide-agent a_rollback` → 2.1 и 2.2 зелёные.
- [x] 3.2 `conversation.rs`: набор `dropped` и список субагентов после `cut` вместе с вложенными. Проверка: `cargo nextest run -p ide-agent conversation` → зелёные.
- [x] 3.3 `lib.rs`: отмена запросов и список в первом пути `rollback`, проверки в `on_update_for_epoch`, `ask_permission`, `elicit` (решения 1–3). Проверка: `cargo nextest run -p ide-agent a_dropped_subagent_no_longer` → зелёный.
- [x] 3.4 Весь crate. Проверка: `cargo nextest run -p ide-agent` → зелёный, существующие тесты не правлены.

## 4. Проверка и коммит

- [x] 4.1 В приложении с правкой повторить 1.2, кадры `after-*.png` в тех же состояниях, темах и размерах. Проверка: откат прошёл без ошибки, карточки и чужих сообщений нет, через 30 секунд `child.txt` такой же, как сразу после отката, следующий ход идёт обычно. Если Codex разбудил основной тред и откат отклонён, прервать этот ход перед откатом, дополнить тест 2.1 и решение 2.
- [x] 4.2 Соседние случаи: субагент из хода 1 при откате хода 2; открытый запрос разрешения; уже закончивший субагент; откат первого хода; два субагента в отменённом ходе. Проверка: как в таблице `proposal.md`; приложение этого worktree остановлено.
- [x] 4.3 `cargo fmt --all --check`, `cargo clippy --workspace --all-targets -- -D warnings`, `cargo nextest run --workspace`, по одной. Проверка: без замечаний, тесты зелёные; если что-то падает, показать, что падает и на `upstream/main`.
- [x] 4.4 `pnpm gen:bindings`. Проверка: `git diff --stat -- src/bindings.ts` → пусто.
- [x] 4.5 Локальный коммит и описание PR 6 по скиллу `pr` в `agent-log.md`: причина, тесты «падают до, проходят после», кадры, версия Codex. Проверка: `git branch --show-current` → `fix/codex-rollback-child-threads`; `git status --short` → пусто; `git diff --stat upstream/main` → только `crates/ide-agent`.

## 5. Закрытие, после слияния

- [x] 5.1 Сверить delta с итогом apply: в ней текущее поведение, без истории и внутренних имён. Проверка: `openspec validate codex-rollback-stops-child-threads --strict` → без ошибок.
- [x] 5.2 Перед архивом прогнать crate на `upstream/main` с этим PR. Проверка: `cargo nextest run -p ide-agent` → зелёный; `rg -n '\[ \]' tasks.md` → осталась только эта группа.

Итог 5.2: `cargo nextest run -p ide-agent --no-fail-fast` на `upstream/main` `624a706c5` (23.12.2026): `1056 tests run: 1056 passed, 6 skipped`.
