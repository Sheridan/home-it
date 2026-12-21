# Tasks

## 1. Скелет legacy/

- [x] 1.1 Создать каталог `legacy/` с `README.md` (соглашения: что уезжает в legacy, формат WHEN.md, формат LEDGER, правило «только repo-side») и `LEDGER.md` (таблица: Роль | Дата | Причина | Ссылка на WHEN.md), плюс пустой `legacy/roles/`. Проверка: `ls legacy/` показывает README.md, LEDGER.md, roles/; `cat legacy/LEDGER.md` содержит заголовок таблицы.

## 2. Проектные скиллы

- [x] 2.1 Создать `.opencode/skills/legacy-retire/SKILL.md`: frontmatter name + description с триггерами («роль X устарела», «role X is deprecated»); workflow — собрать включения роли (плейбуки, meta, group_vars/host_vars) → показать оператору и спросить, что переносить вместе с ролью → получить подтверждение → перенести в `legacy/roles/X` + написать WHEN.md (дата, причина, источники исключений, сопутствующие переменные, чек-лист возврата) → удалить включения из активных плейбуков/ролей → записать снос в `legacy/LEDGER.md`; guardrails — только repo-side (без мутаций хостов; почистка хостов — отдельная операция по workflow/llm-operations), при загрузке в сессии openspec-explore подтвердить выход из explore до записи файлов. Шаблон WHEN.md допустимо положить в `references/` скилла. Проверка: файл существует с валидным frontmatter; после перезагрузки конфига скилл виден в списке доступных с ID `legacy-retire`.

- [x] 2.2 Создать `.opencode/skills/legacy-restore/SKILL.md`: frontmatter с триггерами («роль X больше не legacy», «restore role from legacy»); workflow — перенести роль из `legacy/roles/X` обратно в `roles/` → загрузить stance openspec-explore и задать discovery-вопросы (что поменялось с момента сноса, куда смотреть, живо ли железо) → сверить WHEN.md с текущим кодом (плейбуки, inventory) → предложить точки внедрения → предложить зафиксировать актуализацию и внедрение отдельным OpenSpec change только после подтверждения оператора; guardrails — те же, что в 2.1 (repo-side only, подтверждение при вызове из explore-сессии). Проверка: файл существует с валидным frontmatter; после перезагрузки конфига скилл виден в списке доступных с ID `legacy-restore`.

## 3. Интеграция и реестр

- [x] 3.1 Добавить в `AGENTS.md` (раздел «Workflow — правила LLM-управления») строку: устаревание/возврат ролей — через скиллы `legacy-retire`/`legacy-restore`; канонический контракт — spec `workflow/legacy-roles`. Проверка: `grep -n legacy AGENTS.md` находит новую строку.

- [x] 3.2 Интеграционная проверка: `openspec validate legacy-roles-workflow --strict` проходит без ошибок; ID скиллов не конфликтуют с юзер-левеловыми (`ls ~/.agents/skills/ | grep -i legacy` пусто); `git status` содержит только ожидаемые файлы change'а. Проверка: validate exit 0, проверка конфликтов пуста.

## Workflow follow-up

- Пилот (отдельный прогон, вне этого change): после применения выполнить `legacy-retire` на одной роли (кандидаты — стек 3D-печати: klipper/octoprint/neolink/videostreamer + мёртвый `deploy-3dprint.yaml`) как живую проверку workflow.
- Archive the change after the project's review requirements are satisfied.