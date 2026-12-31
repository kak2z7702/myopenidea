# Живая проверка на Mac (задачи 4.2 и 4.3)

Для агента на машине Alex. Обе сборки с одной машины, отдельный тестовый репозиторий, не этот проект. Перед сборкой занять `heavy-build` на доске, после освободить.

## Сборки

1. `git fetch origin fix/agent-review-lock-stall` и `git fetch upstream main`.
2. «До»: `git worktree add --detach .worktrees/review-stall-before 226ca333`.
3. «После»: `git worktree add --detach .worktrees/review-stall-after origin/fix/agent-review-lock-stall`.
4. В каждом `pnpm install`, затем `pnpm tauri dev`. Запускать по одной сборке.

## Подготовка

1. Тестовый репозиторий: 60 текстовых файлов, один коммит, bare-копия рядом как `origin`, внутри `.worktrees/wt` через `git worktree add`.
2. Включить **Settings › Agents › Review edits in the editor**, режим агента Accept edits.
3. Запустить первую задачу: «измени по одной строке в f1…f40 и жди». Не дожидаясь конца, сделать `git commit --allow-empty` и запустить вторую задачу с такой же долгой работой. В очереди должно быть 40 файлов.

## Нагрузка

В терминале, 60 секунд:

```sh
end=$((SECONDS+60)); i=0
while [ $SECONDS -lt $end ]; do
  i=$((i+1)); echo $i > noise-$((i%20)).txt; echo $i > .worktrees/wt/noise-$((i%20)).txt
  [ $((i%50)) = 0 ] && git commit -q --allow-empty -m n$i
  sleep 0.02
done
```

## Что записать, до и после

Через 20 секунд после начала нагрузки, пока она идёт:

1. Новая задача с текстом «ответь ok»: секунды от отправки до выхода из Starting.
2. Коммит одного файла из окна Commit: секунды.
3. **Push без нового коммита** из IDE в bare-репозиторий: секунды и результат (задача 4.3).
4. `sample <pid> 5 -file before.txt`, затем `grep -c review_changed before.txt` и число потоков в `reconcile`. После фикса фоновый пересчёт должен быть в одном потоке.
5. Память процесса и число запусков `git` за минуту (`sudo fs_usage -w -f exec` или обёртка, указанная в настройке `vcs.git.executable`).
6. Повторить с нагрузкой только в `.worktrees/wt`: растёт ли число пересчётов. Это ответ на открытый вопрос 2.
7. После нагрузки: в очереди те же 40 файлов, Undo File возвращает прежний текст.
8. Запустить claude-задачу три раза подряд: становится ли она ready без ответа (открытый вопрос 1).

Числа внести в design.md, раздел «Что вышло в работе», и отметить 4.2 и 4.3 в tasks.md. Если после фикса что-то всё ещё ждёт, приложить `sample`.
