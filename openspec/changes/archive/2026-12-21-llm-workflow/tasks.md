# Tasks

## 1. AGENTS.md — операционная выжимка

- [x] 1.1 Обновить AGENTS.md: добавить ссылку на канонический spec `workflow/llm-operations` и консолидировать операционную выжимку шести правил workflow (MCP-first для пакетов; check-first `--check --diff`; разрешение оператора перед apply; точечный деплой `--limit`/`--tags`; аудит через session journal mcp-gentoo; запрет правки конфигов хоста fs-инструментами MCP). Привести существующий раздел «Запуск деплоя (строгие правила)» в соответствие со spec (без дублирования). ВРЕМЕННОЕ ПРАВИЛО (запрет apply на период переделки) сохранить. Verify: чтение AGENTS.md показывает все шесть правил, ссылку на spec и сохранённое ВРЕМЕННОЕ ПРАВИЛО.

## 2. Проверка

- [x] 2.1 `openspec validate llm-workflow` — change проходит: дельта-spec `workflow/llm-operations` имеет Purpose + шесть ADDED-требований, каждое хотя бы с одним сценарием WHEN/THEN. Verify: команда завершается с кодом 0.

## Workflow follow-up

- Заархивировать change (`openspec-archive-change`): синк дельты → `openspec/specs/workflow/llm-operations/spec.md`.
- Отметить шаг #5 в `TODO.md` как `[x]` (при архивации).
- Проверить после архивации: `openspec list --specs` (новая способность `workflow/llm-operations`), `openspec show workflow/llm-operations --type spec`, `openspec validate`.