Работаем в отдельном worktree от `upstream/main`. План сверен с d813dc141. Перед началом сверяем номера строк из design.md и смотрим, не появился ли PR по issue 13781 и не влились ли PR 8342 и 12005.

Группы 1–3 это первый PR, группа 4 второй, группа 5 третий. Спека описывает итог всех трёх, поэтому archive после третьего.

## 1. Настройка (crates ide-core, ide-workspace)

- [x] 1.1 Добавить `show_agent_tasks_on_app_icon` в `NotificationSettings` (`crates/ide-core/src/settings.rs`), ключ в списки пользовательских настроек `crates/ide-workspace/src/settings.rs` и `settings_sync.rs`. Сначала тест по образцу `flashing_the_taskbar_for_agent_requests_is_a_user_setting`. Проверка: `cargo nextest run -p ide-core -p ide-workspace` → файл без ключа даёт `true`, проект ключ не меняет, синхронизация его не переносит.
- [x] 1.2 Добавить ключ в `src/features/settings/model/behaviorSchema.ts`, строку с галочкой под настройкой мигания, видимую только при `usePlatform.appBadge`. Проверка: `pnpm vitest run src/features/settings` → при `appBadge: false` галочки нет, остальные на месте.
- [x] 1.3 Тексты в `en.json` и `zh.json`, строка в `docs/en/reference/settings.mdx` и `docs/zh/reference/settings.mdx`. Проверка: `pnpm vitest run src/platform/locales/textCatalog.test.ts src/platform/i18n.test.ts` → проходит.

## 2. Подсчёт (фронтенд и crate openidea)

- [x] 2.1 Вынести правило из `useBadge` в `waitingTasks` и перевести на него `useBadge`. Проверка: `pnpm vitest run src/features/agents` → число на иконке Agents прежнее для задач, которые ждут ответа, прерваны, не прочитаны, готовы и прочитаны.
- [x] 2.2 Написать `src/features/agents/appBadge.ts` и включить в `activate()`, сначала тесты по образцу `taskbarFlash.test.ts`. Проверка: `pnpm vitest run src/features/agents/appBadge.test.ts` → первый набор уходит даже пустым, повторов нет, поток ответа без смены статуса ничего не шлёт, выключенная настройка и закрытый проект дают пустой набор, вспомогательное окно молчит.
- [x] 2.3 Написать `src-tauri/src/app_badge.rs` с хранилищем и чистым подсчётом, команду `window_set_waiting_agent_tasks` в `commands/window.rs`, вызов `forget`. Проверка: `cargo nextest run -p openidea -E 'test(app_badge)'` → объединение без повторов, уход окна, «99+».
- [x] 2.4 Добавить `appBadge` в `usePlatform` (пока `true` только в приложении на macOS) и пересобрать привязки. Проверка: `pnpm vitest run src/platform/platformInfo.test.ts` → проходит; `pnpm gen:bindings` → в diff `src/bindings.ts` и `src-tauri/tests/commands.snap` только новая команда и настройка.

## 3. macOS (crate openidea)

Группы 1–3 влиты в `upstream/main` 26.12.2026, PR 14226. В описании PR указано, что осталось непроверенным на Mac: проект по SSH, выключенные значки в настройках macOS, другой рабочий стол и `pnpm e2e`.

- [x] 3.1 Поставить и снять число через `NSDockTile`, включить возможность `NSDockTile` у `objc2-app-kit`. Проверка: `cargo clippy -p openidea --all-targets -- -D warnings` на macOS → без замечаний.
- [x] 3.2 Пройти в `pnpm dev:app`: два окна проектов, задача без проекта, проект по SSH, закрытие проекта, окна и последнего окна, перезагрузка страницы, своя иконка приложения, выключенная настройка, выключенные наклейки в настройках macOS. Проверка: число совпадает с объединением задач окон, после закрытия не остаётся; снимки Dock приложены к PR.
- [x] 3.3 Снять страницу Notifications в Islands Light, Islands Dark и узком окне. Проверка: снимки до и после, длинная подпись переносится, раскладка цела.
- [x] 3.4 Проверки CI. Проверка: `cargo fmt --all --check`, `cargo clippy --workspace --all-targets -- -D warnings`, `cargo nextest run --workspace`, `pnpm typecheck`, `pnpm lint`, `pnpm format:check`, `pnpm knip`, `pnpm test`, `pnpm build` → без ошибок.

## 4. Windows (crate openidea)

Код лежит в ветке `feat/agent-tasks-taskbar-badge` форка, черновик PR в `pr-2-draft.md`. 27.12.2026 собран и проверен на Windows Server 2025 в GitHub Actions, итоги в `test-windows-results.md`. Для 4.4 осталось пройти сценарии с настоящим агентом и Narrator.

- [x] 4.1 Лист картинок 1–9 и «9+» в четырёх размерах из `scripts/gen-icons.ts`. Проверка: второй запуск `node scripts/gen-icons.ts --badges` не меняет файлы; тест читает из каждого листа 10 разных клеток нужного размера.
- [x] 4.2 Вынести создание `HICON` из `app_icon.rs` и написать отдельную функцию «картинка и описание на кнопке окна». Проверка: `cargo clippy -p openidea --all-targets -- -D warnings` на Windows → без замечаний, тесты `app_icon` проходят.
- [x] 4.3 Ставить общее число каждому окну при изменении и заново по `TaskbarButtonCreated`, включить `appBadge` на Windows, картинка «9+», строки про Windows в `docs/{en,zh}/reference/settings.mdx` и `docs/{en,zh}/guide/agents.mdx`. Проверка: `cargo test -p openidea app_badge` → число, картинка и описание верны для 0, 1, 9, 10 и 120 задач; `pnpm vitest run src/platform/platformInfo.test.ts` → `appBadge` на Windows `true`.
- [ ] 4.4 Пройти `test-windows.md` на настоящей машине с Windows. Проверка: у каждого сценария итог и доказательство в `test-windows-results.md`, снимки приложены к PR, отличия от design записаны в design и в документацию.

## 5. Linux (crate openidea)

Код лежит в ветке `feat/agent-tasks-launcher-badge` форка, черновик PR в `pr-3-draft.md`. В отладочной сборке проверено на Ubuntu Dock и KDE Plasma 5.27, для 5.3 осталось пройти то же с установленным пакетом deb или rpm.

- [x] 5.1 До кода узнать на Ubuntu с GNOME и на KDE Plasma (сделано на 5.27, Plasma 6 нет в Ubuntu 24.04), у кого имя `com.canonical.Unity` и рисуется ли число. Проверка: записаны вывод `busctl --user status com.canonical.Unity`, версии и результат пробного сигнала из соединения, которое остаётся открытым. Если имя свободно, а число рисуется, поправить признак поддержки в design.
- [x] 5.2 Написать отправку через `gio`, слежение за именем и имя ярлыка из `launcher::locate`, добавить `launcher_badge` в `AppInfo` (в веб-версии `false`) и заполнять по нему `appBadge`. Проверка: `cargo nextest run -p openidea -E 'test(app_badge)'` на Linux → верные `application://OpenIDEA.desktop`, `count` и `count-visible`; без владельца имени, в AppImage и Flatpak поддержки нет.
- [ ] 5.3 Пройти на настоящей машине с пакетом deb или rpm: число, перезапуск дока, выход из IDE, рабочий стол без поддержки. Проверка: снимок числа и снимок Settings без галочки приложены к PR.

## 6. Сверка перед archive

- [ ] 6.1 Сверить спеку с результатом. Проверка: `openspec validate agent-tasks-app-icon-badge --strict` → valid; у каждого scenario есть тест или снимок.
- [ ] 6.2 Убедиться, что в спеке нет истории и путей к коду. Проверка: `grep -nE "раньше|прежн|crates/|src/" openspec/changes/agent-tasks-app-icon-badge/specs/agent-app-icon-badge/spec.md` → пусто.
