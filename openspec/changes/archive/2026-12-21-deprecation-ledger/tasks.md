# Tasks

## 1. Реестр DEPRECATION.md

- [x] 1.1 Создать `DEPRECATION.md` в корне repo (рядом с `TODO.md`): заголовок с целью реестра
  (перехват мест, где код устарел; починка — отдельными change'ами по записям), формат записи
  (текст предупреждения; источник — плейбук/роль/задача или файл шаблона; дата обнаружения ГГГГ-ММ-ДД),
  правило дедупликации (не дублировать запись с тем же текстом предупреждения и тем же источником)
  и ссылку на канонический spec `workflow/llm-operations`. Секция записей пуста (известный deprecation
  `from_yaml` уже починен change'ом `firewall-drop-from-yaml`). Проверка: файл существует в корне repo,
  содержит цель, формат, правило дедупликации и пустую секцию записей.

## 2. AGENTS.md — операционная выжимка

- [x] 2.1 Добавить в раздел «Workflow — правила LLM-управления» пункт 7: при обнаружении
  `DEPRECATION WARNING` в выводе прогона ansible (check или apply) — занести запись в `DEPRECATION.md`,
  если эквивалентной ещё нет; правило только перехватывает, починка отдельными change'ами.
  Проверка: в AGENTS.md все семь правил, пункт 7 ссылается на `DEPRECATION.md` и spec.

## 3. TODO.md — согласование

- [x] 3.1 В разделе «Будущие работы» уточнить пункт «чистка deprecated» ссылкой на `DEPRECATION.md`
  как на реестр устаревших мест (источник записей для будущих change'ов). Проверка: пункт упоминает
  `DEPRECATION.md`.

## 4. Проверка

- [x] 4.1 `openspec validate deprecation-ledger` — change проходит: дельта-spec
  `workflow/llm-operations` содержит ADDED-требование с тремя сценариями WHEN/THEN.
  Проверка: команда завершается с кодом 0.

## Workflow follow-up

- Заархивировать change (`openspec-archive-change`): синк дельты → `openspec/specs/workflow/llm-operations/spec.md`.
- После архивации проверить: `openspec show workflow/llm-operations --type spec` — требование
  «Учёт DEPRECATION WARNING в DEPRECATION.md» на месте.