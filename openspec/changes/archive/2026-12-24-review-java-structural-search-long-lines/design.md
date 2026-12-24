# Дизайн: структурный поиск и Locate Duplicates на очень длинных строках

Код читали на upstream/main 120038144, ничего не запускали. Номера строк могут съехать, ищите по именам функций. Пути — от корня worktree. Если `proposal.md` расходится с этим файлом, верен этот файл.

## Что есть сейчас

- `crates/ide-analysis/src/structural.rs`, `search_text`: собирает все совпадения файла в `Vec`, и только потом `search_structurally` обрезает их до `max_matches`. На каждое совпадение копирует строку целиком в `line_text`. Отмену внутри файла не смотрит.
- `crates/ide-analysis/src/lines.rs`, `Lines::pos`: считает столбец UTF-16 проходом от начала строки. На строке в 1 МБ это до миллиона шагов на вызов, а на совпадение вызовов два.
- `crates/ide-analysis/src/duplicates.rs`, `fragment`: строит `Lines::new(text)` заново на каждый фрагмент, хотя текст файла уже лежит в `texts`.

`lineText` никто не читает. Искали `git grep` по всему upstream/main: `StructuralMatch` используют только `crates/ide-analysis`, `crates/ide-host/src/ops/analysis.rs` (пересылает целиком) и `src/features/analysis`. Там `matchLocations` берёт `range`, `buildReplaceEdit` — `range` и `replacement`, превью замены в `AnalysisDialogs.tsx` — `text` и `replacement`. Поле `lineText` встречается только в данных двух тестов. Одноимённые поля в `crates/ide-host/src/mcp` — другие типы.

## Решения

1. Поле `line_text` из `StructuralMatch` удаляем вместе с `Lines::line_text`. Это проще, чем вырезать окно вокруг совпадения, и копий строки не остаётся совсем.
2. `search_text` получает `limit: usize` и `cancel: &CancellationToken`. Перед `.map` ставим `.take_while(|_| !cancel.is_cancelled()).take(limit)`. `find_all` ленивый, поэтому обход дерева на этом останавливается.
3. `search_structurally` передаёт `limit = max as usize + 1`. Лишнее совпадение нужно, чтобы отличить «ровно max» от «больше max»: условие `before + matches.len() as u32 > max` и обрезка ниже остаются как есть.
4. `Lines` хранит опорные точки: сколько единиц UTF-16 лежит до каждого 1024-го байта. Тогда `pos` проходит не больше пары килобайт при любой длине строки и любом порядке вызовов.
5. `Lines` хранит текст как `Cow<'a, str>`, `Lines::new` принимает `impl Into<Cow<'a, str>>`. В `duplicates.rs` карта `texts: HashMap<u32, String>` становится картой `Lines`, а `fragment` получает `&Lines`.

Набросок для `lines.rs`:

```rust
/// Bytes between two checkpoints of `units`.
const STEP: usize = 1024;

pub(crate) struct Lines<'a> {
    pub(crate) text: Cow<'a, str>,
    starts: Vec<usize>,
    /// `units[i]`: UTF-16 units before byte `i * STEP` (rounded down to a character), so that a
    /// column on a very long line (a minified file) isn't counted from the line's start.
    units: Vec<usize>,
}

fn utf16_len(text: &str) -> usize {
    text.chars().map(char::len_utf16).sum()
}

/// `byte` is a character boundary.
fn units_before(&self, byte: usize) -> usize {
    let i = byte / STEP;
    self.units[i] + utf16_len(&self.text[self.text.floor_char_boundary(i * STEP)..byte])
}
```

В `new` точки считаются одним проходом: `units[0] = 0`, дальше для `i` от 1 до `text.len() / STEP` прибавляем `utf16_len` куска между соседними округлёнными границами. В `pos`: если `byte - start <= STEP`, считаем напрямую, как сейчас, иначе `units_before(byte) - units_before(start)`. Прямой путь оставляем намеренно: на обычном коде он дешевле.

В `fragment` начало строки (`text[..start].rfind('\n')`) берём из `Lines` новым методом `line_start(byte)`, то есть `starts[line_of(byte)]`. Значение то же, но без прохода назад.

### Почему не иначе

- Проверка «строка целиком ASCII» ломается от одного не-ASCII символа в бандле.
- Бегущий курсор рассчитан на возрастающие смещения. Начала совпадений идут по порядку, а концы вложенных (`a.b.length` внутри `f(a.b.length)`) нет.

## Инварианты

- `range`, `text`, `replacement`, порядок совпадений, `summary.matches`, `limit_hit` и число файлов не меняются.
- Файл, где совпадений ровно `max_matches`, не выставляет `limit_hit`.
- `pos` по-прежнему принимает смещение за концом текста и внутри символа: сначала округляет вниз.
- `fragment` округляет смещения через `floor_char_boundary`: файл мог измениться между чтениями. Это держит тест `a_file_changed_before_the_report_does_not_split_a_character`.
- `texts` в `duplicates.rs` заполняется лениво, каждый файл отчёта читается повторно один раз. Это держит `report_fragments_reload_text_after_tokenising`.

## Крайние случаи

- Символ из 2–4 байт лежит на границе 1024-го байта.
- Длинная строка вторая или третья в файле, перед ней короткие; `\r\n` в конце.
- Пустой текст и текст ровно в 1024 байта: индекс `byte / STEP` не выходит за `units`.
- Отмена пришла, пока файл загружался или разбирался: совпадений нет, `on_file` не вызван, `summary.cancelled` стоит.

## Что остаётся за рамками

- Разбор файла tree-sitter в структурном поиске не прерывается, а обход файла без совпадений проверяет отмену только на совпадении.
- `replacement` по длине не ограничен.
- Показ тысяч результатов на одной длинной строке в Find Usages: это `review-x-usage-previews-whole-files`.

## Не трогать

`MAX_MATCH_TEXT`, `DEFAULT_MAX_MATCHES`, `MAX_GROUPS`, `MAX_FRAGMENT_TEXT`, поиск дубликатов до построения отчёта, `ops/analysis.rs`, `crates/ide-host/src/mcp`. `src/bindings.ts` руками не править, только `pnpm gen:bindings`.

## Delta

Не нужна: результаты и лимиты те же, меняются время и память. `lineText` — внутренний IPC, по `openspec/config.yaml` он не в спеке. Старый сервер с новым интерфейсом и наоборот работают: интерфейс это поле не читал.

## Чем доказываем

- Тест на отмену внутри файла падает до правки.
- Тесты на столбцы и лимит защищают от изменения результатов.
- Замер до и после на одной машине. PR открываем, если на файле 200 КБ время и пиковая память структурного поиска упали хотя бы в 5 раз, а обычный код не стал медленнее больше чем на 5 %.

## Риски

- Ошибка на единицу в опорных точках даст неверный столбец, а Replace Structurally по нему правит файл. Поэтому тест сверяет `pos` с наивным подсчётом на каждой границе символа.
- Замер до правки может съесть всю память: на 1 МБ и 20 000 совпадений старый код держит около 20 ГБ. До правки берём только маленькие файлы.
