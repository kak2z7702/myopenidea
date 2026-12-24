# agent-rules Specification

## Purpose

TBD - created by archiving change review-mcp-create-rule-overwrites. Update Purpose after archive.

## Requirements

### Requirement: Новое правило не заменяет существующее

Когда пользователь создаёт правило или инструкцию отдельным файлом (Claude Rule, Copilot Instruction, Cursor Rule), а файл с таким именем уже есть, IDE SHALL показать ошибку с путём этого файла и SHALL не менять его. Введённые в диалоге данные SHALL сохраняться, чтобы пользователь мог выбрать другое имя.

#### Scenario: Имя занято

- **WHEN** в проекте есть `.claude/rules/testing.md`, и пользователь создаёт Claude Rule с именем `testing`
- **THEN** диалог показывает ошибку, что файл уже существует, а содержимое `testing.md` прежнее

#### Scenario: Другое имя после отказа

- **WHEN** после отказа пользователь меняет имя на свободное и нажимает Create
- **THEN** правило создаётся с введённым текстом, прежний файл остаётся на месте

#### Scenario: Добавление в AGENTS.md

- **WHEN** `AGENTS.md` уже есть, и пользователь добавляет инструкцию в формате `AGENTS.md`
- **THEN** текст дописывается в конец файла
