# Proposal

## Why

Многие роли repo устарели (IoT-стек: nodered/zigbee2mqtt/mosquitto/homed/yandex2mqtt; 3D-печать: klipper/octoprint/neolink/videostreamer; сироты: boinc, openwebrx, wiki и др.), но остаются в активном дереве и порождают издержки поддержки: чистка merged-vars (2026-12) была вынуждена трогать klipper, octoprint, neolink, wiki, boinc. При этом полностью удалять роли не хочется — железо может вернуться в строй. Единой процедуры «устаревание/возврат» нет: включения ролей разбросаны по плейбукам и meta, контекст «откуда исключена и куда возвращать» теряется.

## What Changes

- Новый каталог `legacy/` в repo: `roles/` для архивных ролей, `LEDGER.md` (реестр сносов: роль, дата, причина, ссылка на WHEN.md), `README.md` (соглашения).
- Два проектных скилла в `.opencode/skills/`:
  - `legacy-retire` (триггер: «роль X устарела»): собрать ссылки роли (плейбуки, meta, vars) → показать оператору и подтвердить → перенести роль в `legacy/roles/X` + написать WHEN.md (дата, причина, откуда исключена, сопутствующие vars, чек-лист возврата) → удалить ссылки из активных плейбуков/ролей → записать в LEDGER.md. Только repo-side.
  - `legacy-restore` (триггер: «роль X больше не legacy»): перенести роль обратно в `roles/` → discovery-вопросы оператору (что поменялось, куда смотреть) в stance openspec-explore → проанализировать WHEN.md против текущего кода → предложить точки внедрения → предложить зафиксировать актуализацию и внедрение отдельным OpenSpec change (только после подтверждения оператора).
- Строка в `AGENTS.md`: устаревание/возврат ролей — через скиллы legacy-retire/legacy-restore; канонический контракт — spec `workflow/legacy-roles`.
- Существующие плейбуки и роли в рамках этого change НЕ меняются: снос конкретных ролей — будущие отдельные прогоны скиллов.

## Capabilities

### New Capabilities
- `workflow/legacy-roles`: lifecycle устаревания и возврата устаревших Ansible-ролей — снос в `legacy/` со снимком WHEN.md и реестром LEDGER, возврат с discovery-вопросами и handoff на OpenSpec change; только repo-side, без мутаций хостов.

### Modified Capabilities

(Нет: требования `workflow/llm-operations` не меняются — операции на хостах по-прежнему подчиняются существующим правилам; legacy-roles — отдельный предмет repo-организации.)

## Impact

- Новые файлы: `legacy/README.md`, `legacy/LEDGER.md`, `legacy/roles/`, `.opencode/skills/legacy-retire/SKILL.md`, `.opencode/skills/legacy-restore/SKILL.md`.
- `AGENTS.md` — одна строка в разделе правил workflow.
- Хосты не затрагиваются: скиллы repo-side; почистка хостов (деинсталляция сервисов/пакетов) — отдельные операции по правилам `workflow/llm-operations` (check-first + разрешение оператора).
- Пилотный снос конкретной роли — первый прогон скилла после применения change, в tasks не входит.