# `settings_get` ходит в хранилище паролей ОС на главном потоке при каждой перезагрузке настроек

Тип — производительность и стабильность (подвисания UI). Нашли при статическом ревью снимка main. Путь вызовов подтверждён по коду; сколько отвечает keychain или libsecret, не измеряли.

## Проблема

1. Пользователь меняет любую настройку. Бэкенд рассылает окнам `SettingsChanged`. В каждом окне `src/features/settings/runtime.ts:66-69` через 30 мс вызывает `loadSettings()`, а та — `commands.settingsGet()` (`src/platform/project.ts:154-156`).
2. На десктопе `settings_get` объявлена с `desktop_body = sync` (`crates/ide-host/src/ops/project.rs:123-130`), её тело — обычная функция `src-tauri/src/commands/app.rs:224-228`, адаптер — `#[tauri::command] pub fn` (`src-tauri/src/commands/mod.rs:121-127`). Значит, она выполняется на главном потоке.
3. `settings_get` вызывает `with_proxy_password` (`crates/ide-host/src/proxy.rs:14-22`) и `with_settings_sync_password` (`crates/ide-host/src/ops/settings_sync.rs:319-328`). Если в памяти нет сессионной копии пароля, каждая зовёт `SecretFile::get` (`crates/ide-ssh/src/secrets.rs:152-175`).
4. `SecretFile::get` берёт общий на процесс мьютекс `LOCK`, читает с диска JSON-индекс и, если пароль прокси или WebDAV сохранён, идёт в хранилище ОС: Keychain на macOS, Credential Manager на Windows, libsecret на Linux. `off_runtime` (`secrets.rs:124-132`) переносит работу на отдельный поток только внутри tokio; на главном потоке рантайма нет, и замыкание выполняется прямо там.
5. Здесь расходится: хранилище паролей может отвечать долго — macOS показывает окно «разрешить доступ», связка ключей GNOME заблокирована, D-Bus медленный. При N окнах главный поток делает до 2·N таких вызовов на одно изменение настройки, и всё это время UI стоит.
6. Тот же `settings_get` зовётся на главном потоке при закрытии окна на macOS (`src-tauri/src/lib.rs:350-351`, обработчик `WindowEvent::Destroyed`).
7. `settings_set` (`src-tauri/src/commands/app.rs:239-254`) тоже держит главный поток: работу она переносит на новый поток только ради большего стека и тут же делает `join()`. Главный поток ждёт записи файла настроек и `apply_setting`.

Где именно проблема: чтение пароля из хранилища ОС и запись настроек идут синхронно на главном потоке, причём чтение — на каждую перезагрузку настроек в каждом окне.

## Что меняем

- Переводим `settings_get` и `settings_set` на `desktop_body = async` или `spawn` и выполняем тело в блокирующем пуле. Поток `spawn_blocking` стартует с чистым стеком в 2 МиБ, так что запас стека для `settings_set`, ради которого сейчас заводится отдельный поток, сохраняется. Это надо перепроверить на Windows (WebView2), откуда и пришло ограничение по стеку.
- Кэшируем оба пароля в памяти (у `Host` уже есть `*_session_password`). Читаем хранилище один раз при старте и после `set`, а не на каждый `settings_get`.
- Вызов в `WindowEvent::Destroyed` на macOS при кэше перестаёт ходить в хранилище.

## Не меняется

- Содержимое ответа `settings_get`: пароль прокси и WebDAV по-прежнему подставляются в настройки для диалога.
- Где и как хранятся пароли.
- Порядок событий `SettingsChanged`.

## Критерий проверки

- Тест с заглушкой `Vault`, которая спит и считает вызовы: повторные `settings_get` с потока без tokio обращаются к хранилищу не больше одного раза.
- Тест, что режим команд `settings_get` и `settings_set` — не `Mode::Sync`.
- Вручную: сохранить пароль прокси, открыть три окна, переключить настройку и смотреть подвисания главного потока (Instruments или `perf`). Не измеряли.

## Открытые вопросы

- Кэш паролей: если пароль поменяли вне приложения (через Keychain Access), мы его не увидим до перезапуска. Устраивает ли это? Можно сбрасывать кэш по ошибке авторизации прокси.
- Хватит ли стека `spawn_blocking` для `settings_set` в debug-сборке на Windows, мы не проверяли.

## Текст для GitHub issue

Title: `settings_get` reads the OS credential store on the main thread on every settings reload

**Summary**

On desktop, `settings_get` and `settings_set` run on the Tauri main thread. `settings_get` fills in the proxy and WebDAV passwords from `SecretFile`, which reads a JSON index from disk and queries the OS credential store (Keychain, Credential Manager, libsecret). Every window reloads settings after each `SettingsChanged`, so one settings change can mean 2 × N credential-store calls on the main thread. Code path confirmed; credential-store latency not measured.

**Mechanism**

1. The user changes a setting; each window gets `SettingsChanged` and calls `loadSettings()` after 30 ms (`src/features/settings/runtime.ts:66-69`, `src/platform/project.ts:154-156`).
2. `settings_get` is `desktop_body = sync` (`crates/ide-host/src/ops/project.rs:123-130`, `src-tauri/src/commands/app.rs:224-228`); the adapter is a plain `#[tauri::command] pub fn` (`src-tauri/src/commands/mod.rs:121-127`), so it runs on the main thread.
3. It calls `with_proxy_password` (`crates/ide-host/src/proxy.rs:14-22`) and `with_settings_sync_password` (`crates/ide-host/src/ops/settings_sync.rs:319-328`), each of which calls `SecretFile::get` (`crates/ide-ssh/src/secrets.rs:152-175`) when no session copy is held.
4. `SecretFile::get` takes a process-wide mutex, reads the index file and calls `vault.get(...)`. `off_runtime` (`secrets.rs:124-132`) runs the closure on the calling thread when there is no tokio context, as on the main thread.
5. Credential stores can block for a long time (macOS access prompt, locked GNOME keyring, slow D-Bus). The UI stalls for that time.
6. On macOS, `WindowEvent::Destroyed` also calls `settings_get` on the main thread (`src-tauri/src/lib.rs:350-351`).
7. `settings_set` (`src-tauri/src/commands/app.rs:239-254`) spawns a thread only for a larger stack and immediately `join()`s it, so the main thread still waits for the settings write and `apply_setting`.

**Expected vs actual**

- Expected: reloading settings never touches the credential store on the UI thread; a slow keychain does not freeze windows.
- Actual: every reload in every window does, on the main thread.

**Proposed fix**

- Make `settings_get` and `settings_set` `desktop_body = async` (or `spawn`) and run the body on the blocking pool. A `spawn_blocking` thread also starts with a fresh 2 MiB stack, which covers the reason `settings_set` uses its own thread (needs a check on Windows/WebView2).
- Cache both passwords in memory (`Host` already has `*_session_password`): read the credential store once at startup and after `set`.

**How to verify**

- Test with a sleeping, call-counting `Vault` stub: repeated `settings_get` calls from a non-runtime thread hit the vault at most once.
- Test that neither command's mode is `Mode::Sync`.
- Manual: save a proxy password, open three windows, toggle a setting, watch for main-thread hangs (Instruments / `perf`). Not measured yet.

## Решение

- Решение: берём с поправкой
- Приоритет: P0, сложность M
- Что поправить в proposal перед apply:
  - Перевести чтение и запись настроек на блокирующий пул. Включить пропущенный `settings_get_global:133–136`.
  - На macOS в `Destroyed` читать только `general.close_without_welcome` через `read_effective`, `reopen_last_project` в `window_groups.rs:821` получать так же.
  - В первом исправлении отказаться от постоянного кэша паролей: сессионные поля имеют отдельную семантику, кэш меняет реакцию на внешнее удаление секрета. Сохранить последовательность записей и уведомлений.
  - `settings_get` и `settings_get_global` возвращают `Settings` напрямую, что расходится с требованием `IdeResult<T>`. Учесть, если меняется тип результата: потребители и `src/bindings.ts` (генерация).
  - Файлы: `crates/ide-host/src/ops/project.rs`, `src-tauri/src/{commands/app.rs,lib.rs,window_groups.rs}`, `src-tauri/tests/blocking_commands.rs`.
- Порядок и зависимости: отдельно и раньше общего аудита `review-core-sync-commands-main-thread`, реализации можно вести параллельно (общие политика режимов команд и тест). Общий файл `project.rs` и `src/bindings.ts`. Подход к временным ошибкам хранилища согласовать с `review-agents-mcp-settings-main-thread`. С `review-net-ssh-secret-main-thread` общий `SecretFile::LOCK`, согласовать стратегию блокирующего пула. Первая волна.
- Не проверено: задержки хранилища, достаточность стека Windows, фактическое число обращений (2·N).
