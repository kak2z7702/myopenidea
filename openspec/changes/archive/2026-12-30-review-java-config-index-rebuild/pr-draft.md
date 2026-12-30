# Черновик PR

Ветка `perf/java-config-index-prefilter` в форке, один коммит 4e5c534a от `upstream/main` 2b2847d3. Открыт 29 декабря: https://github.com/l0ng-ai/openidea/pull/14794.

**Title:** `perf(java): index configuration keys only from files that use @Value`

**Description:**

```markdown
## What and why

With jdtls as the Java server, the first configuration lookup after a Java edit rebuilds the Spring configuration index. Until it is ready, Go to Definition on a configuration key waits and Find Usages keeps loading. On Apache DolphinScheduler that took about 7 seconds after every save.

Files to parse were picked by the word `Value` anywhere in the text, so every file with `getValue()` or `@JsonValue` was parsed with bindings. The filter now looks for an annotation named `Value`. The index is the same. The default server, java-analyzer, is not affected.

## How it was verified

Apache DolphinScheduler (62417acf, Maven import), lookup from the `dolphinscheduler-api` module. Linux x86-64, 4 cores, jdtls 1.63.0 on JDK 25, one server run per build. Median (max) of 7 lookups, each after a one-line edit:

|                             | `main`        | Here          |
| --------------------------- | ------------- | ------------- |
| Files parsed                | 293           | 37            |
| Lookup after saving         | 7.4 s (7.8)   | 0.95 s (1.1)  |
| Lookup with an unsaved edit | 6.7 s (7.8)   | 0.63 s (1.2)  |

- The index is identical: all 2,988 entries, compared as name, Java element and location. For this comparison both builds had a command added that prints the index.
- The first lookup after the server starts is not faster: 23 s on `main`, 25 s here, one run each.
- Annotation processing was off in this measurement: with it, jdtls ran out of file descriptors on this machine.
- `tests/configuration.py` now covers `@Value` through a wildcard import, a qualified name, the same package, a composed annotation and unusual spacing, and checks how many files are parsed. It fails on `main` (12 files parsed, 9 expected) and passes here, also with the stress fixtures and with a real `spring-boot-autoconfigure` jar.
- The other harnesses in `java/java-usages/tests` pass, except `maven-java8.py`, which I did not run (it needs JDK 8).
- `cargo test -p ide-host --test language_smoke -- --ignored --exact java` (`fixtures/java-app`, jdtls with the new jar): 1 passed.
- The jar is rebuilt as 1.23.1; two builds give the same SHA-256, and building `main` the same way gives the jar that is checked in. `cargo test -p ide-sdk java`: 57 passed. `cargo fmt --all -- --check`: clean.
- No visible change apart from the shorter wait.
- Not run: the app itself, `pnpm eval`, macOS and Windows.

## Review focus

The filter looks at the annotation rather than at the import on purpose: a file in the package `org.springframework.beans.factory.annotation` uses `@Value` without importing it (`ParameterResolutionTests` in Spring Framework does). The one thing it no longer finds is a name with a comment or a Unicode escape inside, such as `@/* */Value`.

🤖 Generated with [Claude Code](https://claude.com/claude-code)
```
