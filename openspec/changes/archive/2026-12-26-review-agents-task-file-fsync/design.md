# Дизайн: сбрасывать файл задачи на диск до замены

Код читали на upstream/main 772d08c8d, ide-agent не собирали. Правим одну функцию, `write_file` в `crates/ide-agent/src/lib.rs`, и добавляем один тест в `crates/ide-agent/src/tests.rs`.

## Что изменилось в upstream после замера

Замер делали на b29db1b41. С тех пор `lib.rs` сильно вырос, но `write_file`, `write_sidecar`, `save_locked` и `ide_vfs::sync` работают так же, механизм бага на месте. Появились новые поводы сохранить задачу, например данные о worktree Claude Code, они идут через то же отложенное сохранение раз в 250 мс.

`write_file` зовут не только сохранения разговора, и сброс получат все:

- `write_known` пишет файл с моделями и настройками агентов. Он маленький и пишется редко;
- `mark_expired` в `checkpoint_retention.rs` переписывает файл задачи, когда при открытии проекта удаляет старые копии файлов. Это по одному сбросу на задачу с устаревшими копиями, работа идёт на blocking-потоке. Сброс здесь к месту: следом копии удаляются.

## Решение

```rust
let tmp = path.with_extension("json.tmp");
(|| -> std::io::Result<()> {
    let mut file = std::fs::File::create(&tmp)?;
    file.write_all(bytes)?;
    // Without the flush, a power loss can keep the rename but not the data,
    // and this file is the only copy of the conversation.
    ide_vfs::sync(&file, path)?;
    drop(file);
    std::fs::rename(&tmp, path)
})()
.map_err(|e| e.to_string())?;
```

Создание каталога до этого и счётчик `FILE_WRITES` после остаются как есть. `std::io::Write` импортируем внутри функции.

### Почему при каждом сохранении, а не в конце хода

Каждое сохранение заменяет весь файл. Если промежуточное сохранение не сбросить, оно заменит уже сброшенную версию, и до конца хода под угрозой снова весь разговор. Ход может идти часами.

### Почему не `write_atomic`

- Если в каталоге нельзя создать файл, она пишет прямо поверх старого. Для единственной копии разговора это хуже ошибки.
- Временные файлы у неё с уникальными именами. После падения IDE они остаются в каталоге, а `.json.tmp` перезапишет следующее сохранение.
- Она переносит права старого файла и идёт по символическим ссылкам. Сейчас `write_file` этого не делает, менять незачем.

`write_atomic_strict` поверх старого файла не пишет, но новые файлы создаёт с правами 0600, а остальные отличия те же. По скорости `write_atomic` в замере не отличалась от нашего варианта.

### Если сброс не удался

Ведём себя как при нынешних ошибках записи:

- `write_file` возвращает ошибку до переименования, прежний `<id>.json` цел;
- `save_locked` пишет предупреждение в лог и не отмечает версию сохранённой. Следующее сохранение запишет разговор заново;
- `unload_history_if_idle` не выгружает разговор из памяти;
- `.json.tmp` остаётся до следующего сохранения, как и сейчас.

Файловые системы, которые сброса не умеют (`ENOTTY`, `EINVAL`), `ide_vfs::sync` пропускает. Там всё работает как сейчас, без защиты.

### Windows

`File::create` открывает файл на запись, этого `FlushFileBuffers` достаточно. Файл закрываем до переименования, как сейчас делает `std::fs::write`. Повторять переименование, если файл держит антивирус (`ide_core::replace::rename_over`), здесь не начинаем: это другая проблема.

### Каталог не сбрасываем

После отключения питания может остаться предыдущая версия файла, но целая. `ide_vfs::write_atomic` ведёт себя так же.

## Delta

Нужна: `specs/agent-task-storage/spec.md`. По `openspec/config.yaml` без delta идут рефакторинг, фикс по спеке, ресерч и зависимости. У нас фикс, а про хранение задач агента в спеках ничего нет. Формат файла не меняется.

## Чем доказываем

### Тест, который падает до правки

Отключение питания тест не воспроизводит. Зато он проверяет главное: файл заменяется только после удачного сброса. Код ради него не меняем.

На macOS `/dev/null` принимает запись, а на `F_FULLFSYNC` отвечает `ENODEV`. Эту ошибку `ide_vfs::sync` не пропускает. Тест кладёт на место `.json.tmp` ссылку на `/dev/null`:

```rust
/// `/dev/null` takes the write but not the flush. On Linux it answers EINVAL, which
/// `ide_vfs::sync` accepts from filesystems without fsync, so this runs on macOS only.
#[cfg(target_os = "macos")]
#[test]
fn a_save_that_cannot_be_flushed_keeps_the_previous_file() {
    let dir = tempfile::tempdir().unwrap();
    let path = dir.path().join("task.json");
    write_file(&path, b"previous").unwrap();
    std::os::unix::fs::symlink("/dev/null", path.with_extension("json.tmp")).unwrap();

    let saved = write_file(&path, b"next");

    assert_eq!(std::fs::read(&path).unwrap(), b"previous");
    assert!(saved.is_err());
}
```

Приём проверили на отдельной программе с тем же порядком вызовов (macOS 15, rustc 1.100.0). Без сброса запись «удалась», а файл читается пустым. Со сбросом вернулась ошибка 19, прежний файл цел. Сам тест в `ide-agent` не запускали. Ответ Linux взяли из того, как устроен `/dev/null`, тоже не запускали.

Ограничения, их пишем и в PR:

- тест работает только на macOS, а CI для PR гоняет Rust на Ubuntu и Windows. На macOS он пойдёт в CI ветки main, поэтому в PR прикладываем локальный вывод до и после;
- тест показывает порядок и обработку ошибки. То, что данные переживут отключение питания, следует из документации `fsync`, а не из теста.

Подставляемую функцию сброса и счётчик вызовов не берём: они проверяли бы сами себя и усложнили бы код.

### Замер цены

Числа для PR снимаем на закоммиченной финальной версии. Если после этого код поменялся, повторяем. Сравниваем два исполняемых файла с одним и тем же тестом: в одном `lib.rs` из ветки, в другом из upstream. Продуктовый код для замера не правим.

1. Создать `crates/ide-agent/src/tests/fsync_measure.rs` и временно дописать в конец `tests.rs` строку `mod fsync_measure;`. Старую версию этого теста собирали при замере 2026-12-24, эту не собирали.

   ```rust
   use super::*;

   fn fill(handle: &Task, size: usize) {
       let say = "Checked the parser, \"quoted\" text and a path /a/b/c.rs\nnext line. ".repeat(17);
       let out = "error[E0308]: mismatched \"types\"\n  --> src/lib.rs:10:5\n\tlet x = 1;\n".repeat(44);
       let (mut total, mut n) = (0, 0u64);
       while total < size {
           for entry in [
               json!({"type":"agent","text":format!("{n} {say}"),"sentMs":1.0}),
               json!({"type":"tool","id":format!("t{n}"),"title":"Run cargo test","kind":"execute",
                   "status":"completed","locations":[],"output":format!("{n} {out}"),"diffs":[],
                   "startedMs":1.0,"endedMs":2.0}),
           ] {
               let entry: AgentEntry = serde_json::from_value(entry).unwrap();
               total += serde_json::to_vec(&entry).unwrap().len();
               handle.state.lock().history.conversation.main.push(entry);
           }
           n += 1;
       }
   }

   #[tokio::test(flavor = "multi_thread")]
   #[ignore]
   async fn save_cost() {
       for (size, reps) in [(230_000, 30), (1_000_000, 20), (4_000_000, 10), (10_000_000, 10), (97_000_000, 3)] {
           let tmp = tempfile::tempdir().unwrap();
           let mgr = manager(tmp.path(), Arc::new(FakeAgent::default()));
           let task = idle_task(&mgr, "measure").await;
           let handle = mgr.task(&task.id).unwrap();
           fill(&handle, size);
           handle.persist();
           let bytes = std::fs::read(task_file(tmp.path(), &task.id)).unwrap();
           let alone = tmp.path().join("alone.json");
           for rep in 0..reps + 2 {
               let start = std::time::Instant::now();
               write_file(&alone, &bytes).unwrap();
               let write = start.elapsed();
               std::thread::sleep(Duration::from_millis(10));
               let start = std::time::Instant::now();
               handle.persist();
               let save = start.elapsed();
               std::thread::sleep(Duration::from_millis(10));
               if rep >= 2 {
                   println!("ROW {size} {:.3} {:.3}", write.as_secs_f64() * 1e3, save.as_secs_f64() * 1e3);
               }
           }
           mgr.shutdown();
       }
   }
   ```

2. Из корня worktree собрать оба файла. Профиль `release-fast` оптимизирует как релиз, но без LTO.

   ```bash
   OUT=$(mktemp -d); BASE=$(git merge-base HEAD upstream/main)
   build() {
     cargo test -p ide-agent --profile release-fast --lib --no-run 2>&1 | tee "$OUT/build-$1.log"
     cp "$(sed -n 's/.*Executable unittests .*(\(.*\))$/\1/p' "$OUT/build-$1.log")" "$OUT/$1"
   }
   build after
   git restore --source="$BASE" -- crates/ide-agent/src/lib.rs
   build before
   git restore --source=HEAD -- crates/ide-agent/src/lib.rs
   ```

   Ветка перед этим должна стоять на свежем upstream/main, иначе в `before` попадёт разница не только от нашей правки. Проверка: `git diff "$BASE" --stat -- crates/ide-agent/src/lib.rs` показывает только `write_file`.

3. Запустить по очереди, по три раза каждый. Других тяжёлых сборок в это время быть не должно.

   ```bash
   (cd crates/ide-agent && for v in before after after before before after; do
     "$OUT/$v" --ignored --exact --nocapture --test-threads=1 tests::fsync_measure::save_cost \
       | sed -n "s/.*ROW/$v/p" >> "$OUT/rows.txt"
   done)
   ```

4. Посчитать медиану и максимум. Колонки: версия, размер, повторов, запись, сохранение целиком.

   ```bash
   python3 -I - "$OUT/rows.txt" <<'PY'
   import collections, statistics, sys
   rows = collections.defaultdict(list)
   for line in open(sys.argv[1]):
       version, size, write, save = line.split()
       rows[int(size), version].append((float(write), float(save)))
   for (size, version), got in sorted(rows.items(), key=lambda r: (r[0][0], r[0][1] == "after")):
       cells = [f"{statistics.median(c):.1f} (max {max(c):.1f})" for c in zip(*got)]
       print(version, f"{size / 1e6:.2f} MB", f"n={len(got)}", *cells, sep=" | ")
   PY
   ```

5. Убрать тест: `git restore crates/ide-agent/src/tests.rs`, удалить `fsync_measure.rs`. `git status --short` должен быть пустым.

В `agent-log.md` записать таблицу, хеш коммита, хеш `$BASE`, модель Mac, версию macOS и тип диска. Временная папка теста лежит на том же томе, что и домашний каталог; на другой машине проверить через `df`. Ориентир — таблица в proposal: на 0,23 МБ сохранение дольше примерно на 5 мс, на 10 МБ на 9–10 мс, на 97 МБ на 46 мс. Если вышло вдвое больше, остановиться и спросить координатора.

## Риски

- На медленном или сетевом диске сброс может стоить намного дороже, не измеряли. Ждать будут запрос разрешения, смена статуса и выход из IDE: он сохраняет задачи по очереди.
- Если диск отвечает на сброс ошибкой, которой нет в списке терпимых, задачи перестанут сохраняться, хотя сейчас сохраняются. Так уже ведёт себя всё, что пишет через `write_atomic`.
- `lib.rs` правит и ветка agent-inline-review (PR #13655). Функции разные, но возможен конфликт при ребейзе.
- Тест про вопрос дочернего агента OpenCode со сбросом падал под нагрузкой: он подписывался на события между появлением запроса и уведомлением о нём, а сброс растянул этот промежуток. Поправили тест, в продукте уведомлений столько же.

## Черновик PR

Title: `fix(agents): flush task files to disk before replacing them`

Ветка: `fix/agent-task-file-sync` на upstream/main `1f4e7a17b`, коммиты `fb026304a` (сброс) и `a8bc80a0f` (тест). Замер снят до ребейза; `write_file`, `save_locked` и `ide_vfs::sync` с тех пор не менялись. Соседнего issue нет, строку `Closes` убираем.

```markdown
## What and why

An agent conversation is stored in one file, and every save replaces it: write `<id>.json.tmp`, rename it over `<id>.json`. The data was never flushed, so a power loss or system crash could keep the rename but not the data. The file is then empty or cut short, and the task is missing from the list after a restart. Each save now flushes the data before the rename, and a failed flush leaves the previous file in place, like any other write error.

The flush has to be on every save: an unflushed save in the middle of a turn would replace a flushed file. The subagent progress file is still written without a flush, because the task file is the fallback for it.

## How it was verified

No visible change.

- New test `a_save_that_cannot_be_flushed_keeps_the_previous_file`. The temporary file points to `/dev/null`, which on macOS takes the write and refuses the flush. Without the fix the previous conversation is replaced and reads back empty: `assertion left == right failed, left: []`. With the fix it passes. It runs on macOS only, so the Ubuntu and Windows jobs of this PR skip it; I ran it locally.
- I did not reproduce a power loss. The test covers the order (flush, then replace) and the error path.
- On `a8bc80a0f` (main `1f4e7a17b`): `cargo clippy -p ide-agent --all-targets -- -D warnings` and `cargo fmt --all --check` are clean. `cargo nextest run -p ide-agent`, three runs: 1120 passed, 6 skipped in two of them; in one, 1119 passed and `fork_session_uses_the_id_copilot_assigns` failed. That test reads the session id before the fake agent's reply is applied, and fails without this change too: 9 of 1600 parallel runs with `lib.rs` from main, 15 of 1600 here. It is not changed in this PR.
- One test is changed: `an_opencode_child_that_asks_or_ends_as_the_turn_does_finishes_the_task_once` started watching events after the permission request appeared but before its notification, which follows the save. The longer save made it see that notification (353 of 800 runs under parallel load). It now waits for the notification, checks there is exactly one, and then watches the end of the turn: 0 of 800.
- The file format is unchanged; existing task files are read as before.

Cost of one save, median (max), Apple M4 (Mac16,13), macOS 15.8.4, internal SSD, `release-fast` build. Measured before the last rebase, on main `7f0947064` with and without the flush; `write_file`, `save_locked` and `ide_vfs::sync` have not changed since:

| Conversation | Before, ms | After, ms |
| ------------ | ---------- | --------- |
| 0.23 MB      | 1.7 (2.4)     | 7.2 (10.4)    |
| 1 MB         | 3.9 (4.7)     | 9.6 (12.6)    |
| 4 MB         | 8.6 (12.2)    | 15.4 (18.4)   |
| 10 MB        | 18.9 (20.9)   | 28.0 (35.7)   |
| 97 MB        | 163.8 (250.4) | 210.5 (229.3) |

Saves hold the task's file lock, not its state lock, so streaming does not wait for them. The one exception is unloading an idle conversation. Linux, Windows and slow or network disks were not measured.

## Review focus

Whether this cost is fine on every save. `write_file` also writes the saved agent settings and marks expired checkpoints, so those are flushed too.
```
