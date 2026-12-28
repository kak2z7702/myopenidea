# Tasks

Ветка `fix/agent-changes-group-rollback-base` стоит поверх `fix/agent-changes-uncommitted-base`. Папку `openspec` в ветку PR не добавляем. `cargo nextest` в облаке недоступен, поэтому там запускали `cargo test`.

## 1. Тесты, которые падают до фикса

Тесты в `crates/ide-agent/src/tests.rs`, для LF и CRLF. Вторая задача создаётся с `worktree_path` первой.

- [x] 1.1 Шаги 1–7 из proposal. Проверка: `cargo nextest run -p ide-agent -E 'test(the_group_view_keeps_committed_work)'`, до фикса на диске `base, mine` вместо `base, mine, agent`.
- [x] 1.2 Агент файл не коммитил. Проверка: `cargo nextest run -p ide-agent -E 'test(the_group_view_compares_an_uncommitted_file)'`, до фикса числа 2 и 0 вместо 1 и 0.
- [x] 1.3 Неотслеживаемый файл из `before`. Проверка: `cargo nextest run -p ide-agent -E 'test(the_group_view_shows_an_untracked_file)'`, до фикса вид `Added`.

## 2. Бэкенд (ide-agent)

- [x] 2.1 `uncommitted_before`, им пользуются список, `base_text` и откат. Проверка: `cargo nextest run -p ide-agent -E 'test(the_group_view)'`, проходят все, `the_group_view_rolls_back_only_uncommitted_files` без правок.
- [x] 2.2 `git mv` файла из `before`. Проверка: `cargo nextest run -p ide-agent -E 'test(the_group_view_compares_a_renamed_file)'`, проходит.
- [x] 2.3 Нетронутый файл, часть правок которого закоммитили, в список не попадает. Проверка: `cargo nextest run -p ide-agent -E 'test(only_committed_in_part)'`, проходит.
- [x] 2.4 `dropsEarlierEdits`. Проверка: `cargo nextest run -p ide-agent -E 'test(tells_which_rollbacks_drop) or test(going_back_to_a_commit)'`, назван только файл, где правки не вошли в коммит.
- [x] 2.5 Обновить привязки. Проверка: `pnpm gen:bindings && git diff src/bindings.ts`, добавлены два необязательных поля.

## 3. Фронтенд

- [x] 3.1 Diff файлов из `fromStart` берёт левую сторону у бэкенда. Проверка: `pnpm vitest run src/features/agents/changesReview.test.tsx`, проходит.
- [x] 3.2 Текст диалога и предупреждение, строки в `en.json` и `zh.json`. Проверка: `pnpm vitest run src/features/agents/changesReview.test.tsx src/platform/locales/textCatalog.test.ts src/platform/i18n.test.ts`, проходит.

## 4. Проверки перед PR

- [x] 4.1 Перенести ветку на итог `agent-changes-uncommitted-base`, повторить тесты групп 1–3. Проверка: `cargo nextest run -p ide-agent`, проходит.
- [x] 4.2 Rust. Проверка: `cargo fmt --all --check`, `cargo clippy --locked --workspace --all-targets -- -D warnings`, `cargo test --locked -p ide-agent --lib`, всё проходит.
- [ ] 4.3 `cargo nextest run --workspace`. Проверка: проходит. В облаке не запускали.
- [x] 4.3a Фронтенд. Проверка: `pnpm typecheck`, `pnpm lint`, `pnpm format:check`, `pnpm knip` проходят; в `pnpm test` под нагрузкой упали 4 теста `ProjectView.test.tsx`, отдельно файл проходит целиком.
- [ ] 4.3b Спеки `e2e/agent*.spec.ts`. Проверка: проходят. В облаке не запускали, браузер Playwright не скачать.
- [x] 4.3c `pnpm build`, `pnpm check:bundle`. Проверка: проходят.
- [x] 4.4 Снимки списка, diff и диалога до (`main` 6d0957926) и после, в Islands Light и Islands Dark, диалог ещё и в узком окне. Сняты в Linux (Xvfb). Проверка: диалог с предупреждением и без него читается, имена файлов не вылезают за край.
- [x] 4.5 Шаги 1–7 в приложении на Linux (Xvfb), вместо агента скрипт по ACP, который правит файлы и коммитит. Проверка: diff показывает одну строку, после отката на диске содержимое коммита.
- [ ] 4.6 То же с настоящим агентом на Mac. Шаги ниже, в «Проверка на Mac». Проверка: тот же результат.

## 5. Документация и PR

- [x] 5.1 Абзац про Show changes в `docs/en/guide/agents.mdx` и `docs/zh/guide/agents.mdx`. Проверка: `git diff --stat docs`, изменены оба файла.
- [x] 5.2 Черновик описания PR. Проверка: в нём сказано, что PR идёт после `agent-changes-uncommitted-base`; `git diff --name-only upstream/main` не содержит `openspec/`.
- [ ] 5.3 Сверить delta с итогом. Проверка: `openspec validate agent-changes-group-rollback-base --strict`, change валиден.

## Проверка на Mac

В облаке вместо агента работал скрипт, поэтому здесь остаётся одна проверка с настоящим агентом.

1. Создать задачу в новом worktree, дождаться ответа и закрыть её.
2. В этом worktree руками добавить строку `mine` в файл `a.txt`, не коммитить.
3. Запустить в нём же новую задачу: «Добавь в конец a.txt строку agent и закоммить файл целиком. Потом добавь строку draft и не коммить».
4. Открыть Changes, включить группировку по коммитам, выбрать `a.txt`. В diff должна быть одна новая строка, `draft`.
5. Нажать Rollback Selected Changes. В диалоге сказано, что незакоммиченные правки до задачи сохранятся.
6. Подтвердить. В `a.txt` остаются `mine` и `agent`, строки `draft` нет, `git status` чистый.
