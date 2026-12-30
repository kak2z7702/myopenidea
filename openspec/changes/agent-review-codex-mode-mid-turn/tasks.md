# Tasks

Код пишем в уже существующем worktree `.worktrees/codex-mode-mid-turn`. Папку `openspec` в ветку PR не добавляем. Коммит — по слову пользователя, push и PR делает он сам. Меняется crate `ide-agent`.

Перед тяжёлой сборкой занимаем `heavy-build` на доске агентов и освобождаем после.

## 1. Подготовка и падающие тесты

- [x] 1.1 Проверить по протоколу открытый вопрос 1 из design.md: обычный ход с Plan и Full access, затем `review/start` с просьбой создать файл. Скрипт за образец — `~/.cache/openidea-codex-mode-mid-turn/script/proto.py`, каталог временный. Проверка: в журнале видно, создан ли файл и с какой политикой шёл подагент; результат и версия codex-cli записаны в design.md. Если файл создан, остановиться и спросить пользователя.
- [x] 1.2 Завести ветку от свежего `upstream/main`: `git fetch upstream`, затем `git switch --no-track -c fix/agent-review-codex-mode-mid-turn upstream/main`. Проверка: `git branch --show-current` → `fix/agent-review-codex-mode-mid-turn`; `git branch -vv` → upstream у ветки нет; номера строк из design.md сверены с новым кодом.
- [x] 1.3 Подставной app-server для тестов ревью Codex по образцу `native/codex/reconnect_tests.rs`: держит ход открытым, отвечает на `review/start` и `thread/compact/start`, умеет задержать ответ на `turn/start`, запоминает политику каждого хода; проект — Git-репозиторий. Проверка: `cargo nextest run -p ide-agent codex` → старые тесты проходят, пробный ход в Full access даёт правку на ревью.
- [x] 1.4 Тесты, которые без фикса падают: уход из Full access в Ask, Read-only, Workspace access и Auto review; Plan включили посреди хода в Full access; Plan выключили в ходе, начатом с ним; настройку включили после ухода из Full access; `/review` после хода в Full access при выбранном Ask; `/review` после хода с Plan и Full access (Plan остаётся выбранным); `/review` первым сообщением, когда разговор открыт с полным доступом. Проверка: `cargo nextest run -p ide-agent codex` → падают именно они и именно на проверке очереди ревью; вывод сохранён вне репозитория для PR.
- [x] 1.5 Тесты, которые закрепляют нынешнее поведение: переход в Full access из четырёх остальных режимов; переход туда и обратно; следующий ход после смены режима; выключение настройки посреди хода; `/review` после хода в Ask при выбранных Ask и Full access. Проверка: `cargo nextest run -p ide-agent codex` → проходят до фикса.
- [x] 1.6 Перенести из `~/.cache/openidea-review-bypass-modes/full.patch` тест `switching_to_bypass_reviews_the_edit_waiting_for_permission` и ветку `write after permission:` в `FakeAgent`, больше ничего. Проверка: `cargo nextest run -p ide-agent switching_to_bypass_reviews_the_edit_waiting_for_permission` → проходит до фикса; если поставить `approve_pending()` раньше первого `sync_review_mode()` в `set_task_config` (`lib.rs:4254`), падает; перестановка возвращена.

## 2. Фикс

- [x] 2.1 Драйвер помнит режим разговора: из ответа на открытие до `fit_mode()`, затем из успешного `turn/start` (design.md, решение 2). Тест: открытие нового, возобновлённого и форкнутого разговора, отказ на `turn/start` режим не меняет, `/review` и `/compact` сообщают режим разрешений последнего обычного хода без Plan, в том числе после хода с Plan. Проверка: `cargo nextest run -p ide-agent codex` → новые тесты драйвера проходят.
- [x] 2.2 Драйвер отправляет `_openidea/turn_mode` перед каждым ходом (у `/review` и `/compact` с `plan: false`) и ждёт ответа, менеджер принимает его только от `Driver::Codex` и хранит в `TaskState`, сбрасывает в начале и в конце хода (решения 1, 3, 5). Тест: смена режима, пока ответ на `turn/start` задержан, не меняет режим хода; ошибка менеджера ход не останавливает; после отмены и после ошибки хода режим сброшен. Проверка: `cargo nextest run -p ide-agent codex` → проходят.
- [x] 2.3 Правило из таблицы design.md в `review.rs`, ответ считается в момент записи (решение 4). Табличный тест на все строки таблицы, в том числе «ещё не известен». Проверка: `cargo nextest run -p ide-agent` → проходят тесты из 1.4, 1.5 и 1.6, а `mode_switch_plan_accept_bypass_default_and_toggle` и `reviewable_modes` проходят без изменений.
- [x] 2.4 Проверить порядок взятия замков «очередь ревью, затем задача» по всем местам, которые затрагивает фикс: поискать обратный порядок (замок задачи, под ним замок очереди) в `crates/ide-agent`. Проверка: список просмотренных мест и вывод записаны в журнал.

## 3. Проверки перед PR

- [ ] 3.1 Проверки CI, по одной команде, на последней версии ветки. Проверка: `cargo fmt --all --check`, `cargo clippy --workspace --all-targets -- -D warnings`, `cargo nextest run -p ide-agent`, `cargo nextest run -p ide-host agent_review`, `cargo nextest run --workspace` → всё проходит; если что-то упало и не относится к change, это сверено с чистым `upstream/main`.
- [ ] 3.2 Типы IPC не изменились. Проверка: `pnpm gen:bindings`, затем `git status --short src/bindings.ts` → пусто.
- [ ] 3.3 Живая проверка в приложении из worktree по скиллу `verify`: ход в Full access, правка, посреди хода выбрать Ask, вторая правка, затем следующий ход. Проверка: обе правки первого хода помечены; следующий ход прислал запрос, и его правка не помечена; версия app-server записана.
- [ ] 3.4 Живая проверка `/review` там же: после хода в Full access выбрать Ask и отправить `/review` с просьбой изменить файл. Проверка: правка помечена. Заодно перезапустить приложение и повторить `/review` первым сообщением; какой режим вернул `thread/resume`, записать в design.md.
- [ ] 3.5 Собрать доказательства для PR вне репозитория: вывод тестов до и после, снимки «до» и «после» в одном состоянии и размере окна (снимки «до» — в `~/.cache/openidea-codex-mode-mid-turn/shots/`), шаги воспроизведения, черновик описания по `.github/pull_request_template.md`. Проверка: на снимках и в выводе нет личных данных; `git status` в worktree показывает только код и тесты; приложение и dev-сессия остановлены.

## 4. Сверка перед archive

- [ ] 4.1 Сверить deltas с тем, что вышло в работе, убрать из MODIFIED историю, перенести в design.md ответы на открытые вопросы. Проверка: `openspec validate agent-review-codex-mode-mid-turn --strict` → change валиден; у каждого scenario про Codex есть тест.
- [ ] 4.2 Последний прогон crate. Проверка: `cargo nextest run -p ide-agent` → всё проходит.
