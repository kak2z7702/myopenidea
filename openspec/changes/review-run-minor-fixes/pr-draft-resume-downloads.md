# Черновик PR: пункт 4, докачка архивов

Открыт 29 декабря: https://github.com/l0ng-ai/openidea/pull/14778. Ветка `fix/resume-tool-downloads` в форке, один коммит 14bc525f от `upstream/main` 2b2847d3. С веткой пункта 5 (`fix/tool-update-check-bounded`) сливается без конфликтов.

Уточнения к proposal:

- Одной папки для частичных файлов мало. Когда сеть зависла, curl с `--retry` сам стирает всё, что скачал, и начинает заново. Поэтому повторы для загрузок теперь делает `Http::download`.
- Cancel удаляет скачанное (вопрос из proposal), полный диск тоже. Остальное удаляется после установки или при запуске IDE, если не тронуто неделю.
- Без опубликованного SHA-256 не докачиваем: нечем проверить, что две части от одного файла.
- Если склеенный файл не прошёл проверку SHA-256, он сразу качается с нуля в той же попытке.
- Не покрыто: IDE закрыли или она упала во время загрузки; загрузки сервера удалённой разработки и Android preview (кроме повтора внутри одной попытки).

**Title:** `fix(tools): continue interrupted tool and JDK downloads`

**Description:**

```markdown
## What and why

When the network dropped while a tool or a JDK was downloading, installing it again started from zero. `Http::download` can continue a partial file, but the install deleted that file after every failure. And when a connection hangs, curl's own `--retry` throws away what it received before it tries again.

What was downloaded before the network failed now stays in `<tools>/.partial/`, and the next install continues it. Downloads do curl's two retries themselves, so a retry continues too. This covers release tools, JDKs and language server updates downloaded ahead.

## How it was verified

A 200 MB JDK archive from a local server that stops at 90%, with real curl 8.5. MB sent by the server until the JDK was installed:

| Network | main | here |
| --- | --- | --- |
| Connection dropped, installed again | 380 | 200 |
| Connection hung, network down, installed again | 380 | 200 |
| Connection hung, then worked on curl's retry | 380 | 200 |

- Nine new tests. Eight fail with `main`'s code: a release and a JDK continue where they stopped, damaged bytes are downloaded again in the same attempt, each mirror continues its own bytes, cancelling and a full disk leave nothing, old files are removed at start-up, a hung download continues in the same call. The ninth checks that nothing is continued without a published checksum. 20 runs in a row passed.
- `cargo test -p ide-tools -p ide-agent -p ide-android-preview`: all pass except two `ide-tools` tests that fail the same way on `main` on this machine (`a_curl_43_names_the_proxy_it_died_in`, `compressed_tar_cannot_escape_or_retain_special_bits`).
- `cargo clippy --all-targets -- -D warnings` for the same crates and `cargo fmt --all --check`: clean.
- No visible change, except that progress starts from the part already downloaded.
- Not run: the rest of the workspace, macOS and Windows, a real install in the app.

## Review focus

- Only downloads with a published SHA-256 are continued. If the joined file does not match it, the file is downloaded again from zero right away.
- Cancel deletes the partial file. One that nobody continues is deleted at start-up after a week.
- A download's retry no longer waits for `Retry-After`; it waits 1 s, then 2 s, as it already does with curl 8.14. Other requests are unchanged.

🤖 Generated with [Claude Code](https://claude.com/claude-code)
```
