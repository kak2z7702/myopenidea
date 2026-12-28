## 1. Очередь

- [x] 1.1 Счёт размера текстов очереди и предел 64 МиБ (`crates/ide-agent/src/review/files.rs`)
- [x] 1.2 Файл, которому нет места, остаётся вне очереди до конца идущих ходов, в том числе после переименования в IDE
- [x] 1.3 Событие `Review` один раз за ход говорит, что очередь не вместила файл

## 2. Интерфейс и документация

- [x] 2.1 Уведомление, строки в `en.json` и `zh.json`
- [x] 2.2 `docs/en` и `docs/zh`, `guide/agents.mdx`

## 3. Проверка

- [x] 3.1 Тест `agent_review_queue_has_a_total_size`: на main падает, с фиксом проходит
- [x] 3.2 Тесты `review::files` и чтение очереди, сохранённой без лимита
- [x] 3.3 Снимок уведомления в Islands Light и Islands Dark
- [x] 3.4 `ide-agent` и тесты ревью `ide-host`, clippy этих двух crates, fmt, typecheck, lint, format:check, knip, тесты затронутого фронтенда
