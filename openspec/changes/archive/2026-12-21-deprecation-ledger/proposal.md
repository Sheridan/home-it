# Proposal

## Why

Deprecation warnings в выводе ansible-прогонов сейчас живут только в логе конкретного запуска и теряются.
Уже случавшийся пример — `DEPRECATION WARNING` про `from_yaml` в `roles/firewall/templates/etc/nftables/sets_common.j2`,
вскрытый при прогоне роли firewall и починенный change'ом `firewall-drop-from-yaml`; без случайного наблюдения такое место
устаревшего кода остаётся невидимым, пока не сломается на новой версии ansible-core.
В TODO.md уже стоит будущая работа «чистка deprecated», но нет системного механизма её сбора.
Нужно правило: каждый раз, когда LLM видит `DEPRECATION WARNING` в выводе ansible, он заносит его в `DEPRECATION.md` —
реестр устаревших мест, из которого потом будут создаваться отдельные change'ы по починке.

## What Changes

- **Новое требование в способности `workflow/llm-operations`**: если в выводе ansible-прогона (check или apply)
  присутствует `DEPRECATION WARNING`, LLM SHALL добавить запись об этом предупреждении в `DEPRECATION.md`
  (корень repo), если эквивалентной записи там ещё нет (дедупликация по «текст предупреждения + источник»).
- **Только перехват, не починка**: правило фиксирует устаревшее место в реестре; исправление — отдельный change
  (по образцу `firewall-drop-from-yaml`), создаваемый позже по записям реестра.
- **Новый файл `DEPRECATION.md`** в корне repo — реестр с описанием формата записей (создаётся пустым-заготовкой
  в рамках этого change'а; заполняется по мере прогонов).
- **Обновление `AGENTS.md`** — новая строка в выжимке правил Workflow (spec остаётся каноническим источником).

## Capabilities

### New Capabilities

- Нет.

### Modified Capabilities

- `workflow/llm-operations`: добавляется требование «Учёт DEPRECATION WARNING в DEPRECATION.md» —
  поведение агента при обнаружении deprecation-предупреждений в выводе ansible (ранее не Covered).

## Impact

- `openspec/specs/workflow/llm-operations/spec.md` — новый requirement (появится после архивации change'а).
- `AGENTS.md` (корень repo) — раздел «Workflow — правила LLM-управления»: пункт о реестре deprecations.
- Новый файл `DEPRECATION.md` в корне repo (заготовка с форматом записей).
- **Хосты не затрагиваются**: change только policy/документация; прогонов на хосты нет.
- **Код/роли не меняются**: починка найденных deprecations — отдельные будущие change'ы.
- Запись в `DEPRECATION.md` — правка repo, а не мутация хоста: не конфликтует с правилом
  «разрешение оператора перед apply» и выполняется даже по итогам read-only прогонов (`--check`).