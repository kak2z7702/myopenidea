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

- [ ] 4.1 Перенести ветку на итог `agent-changes-uncommitted-base`, повторить тесты групп 1–3. Проверка: `cargo nextest run -p ide-agent`, проходит.
- [ ] 4.2 Rust. Проверка: `cargo fmt --all --check`, `cargo clippy --workspace --all-targets -- -D warnings`, `cargo nextest run --workspace`, всё проходит.
- [ ] 4.3 Фронтенд. Проверка: `pnpm typecheck`, `pnpm lint`, `pnpm format:check`, `pnpm knip`, `pnpm test`, `pnpm build`, `pnpm check:bundle`, спеки `e2e/agent*.spec.ts`, всё проходит.
- [ ] 4.4 Снимки списка, diff и диалога до и после, с последнего коммита ветки, в Islands Light и Islands Dark, диалог ещё и в узком окне. Проверка: диалог с предупреждением и без него читается, имена файлов не вылезают за край.
- [x] 4.5 Шаги 1–7 в приложении на Linux (Xvfb), вместо агента скрипт по ACP, который правит файлы и коммитит. Проверка: diff показывает одну строку, после отката на диске содержимое коммита.
- [ ] 4.6 То же с настоящим агентом на Mac. Проверка: тот же результат.

## 5. Документация и PR

- [x] 5.1 Абзац про Show changes в `docs/en/guide/agents.mdx` и `docs/zh/guide/agents.mdx`. Проверка: `git diff --stat docs`, изменены оба файла.
- [x] 5.2 Черновик описания PR. Проверка: в нём сказано, что PR идёт после `agent-changes-uncommitted-base`; `git diff --name-only upstream/main` не содержит `openspec/`.
- [ ] 5.3 Сверить delta с итогом. Проверка: `openspec validate agent-changes-group-rollback-base --strict`, change валиден.
