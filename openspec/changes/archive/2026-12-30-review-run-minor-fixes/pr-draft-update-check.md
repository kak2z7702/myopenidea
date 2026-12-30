# Черновик PR: пункт 5, проверка обновлений

Открыт 29 декабря по слову Алекса: https://github.com/l0ng-ai/openidea/pull/14779. Текст в PR совпадает с этим. Ветка `fix/tool-update-check-bounded` в форке, один коммит ec43c173 от `upstream/main` 2b2847d3.

От proposal отошли в двух местах:

- Ограничены только npm-запросы, по четыре сразу. Запросы curl идут как раньше: 39 штук вместе занимают около 70 МБ, а при недоступном GitHub очередь растянула бы проверку на минуты.
- Без сети npm висит все 60 секунд на каждом запросе, и очередь из 28 запросов заняла бы семь минут. Поэтому, если за 60 секунд npm не ответил ни разу, оставшиеся запросы не запускаем.

**Title:** `fix(tools): run a few npm lookups at a time in the tool update check`

**Description:**

```markdown
## What and why

The daily update check of the installed language servers and tools started one `npm view` for every npm tool, all at the same moment. Each is a Node process, so with every npm tool installed that is 28 of them at once and about 0.9 GB of memory while someone is working.

Four now run at a time. Offline, npm keeps retrying until our 60 s timeout, so taking turns alone would stretch the check to 7 minutes: when no lookup has answered within that time, the ones still waiting are not started. Release lookups (curl) still run together: 39 of them take about 70 MB in total.

## How it was verified

- New test `npm_update_lookups_take_turns`: it counts the npm processes running at once, then checks that offline only the first ones are started. With the limit taken out it fails with "28 npm processes at once"; without the offline rule it fails with "28 lookups waited for the timeout".
- Measured `Tools::updates` with all 28 npm tools the check covers, Linux, 4 cores, Node 22.24, debug build. Memory is the peak of the child processes (PSS):

| | main | this PR |
| --- | --- | --- |
| Real npm and registry, 3 runs | 28 processes, 880–955 MB, 2.6–2.9 s | 4 processes, 201–206 MB, 2.9–3.2 s |
| Real npm, registry refuses connections | 28 processes, 60 s | 4 processes, 60 s |
| Stand-in npm that takes 3 s to answer | 3 s | 21 s |

- All 28 updates were found before and after. The last row is the cost: when the registry is slow, a check of many tools takes longer in the background.
- `cargo test -p ide-tools --no-fail-fast`: 259 passed, 2 failed (`compressed_tar_cannot_escape_or_retain_special_bits`, `a_curl_43_names_the_proxy_it_died_in`); the same 2 fail on `main` on this machine. `cargo clippy -p ide-tools --all-targets -- -D warnings`, `cargo fmt --all --check`: pass.
- No visible change.
- Not run: the workspace tests, the running app, macOS, Windows, pnpm. The release lookups were measured with curl against a local server, not GitHub.

🤖 Generated with [Claude Code](https://claude.com/claude-code)
```
