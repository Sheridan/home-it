# Proposal

## Why

Шаг #2 плана LLM-миграции (TODO.md). Целевая картина: Ansible — детектор drift'а пакетов
(модуль `portage_state`, шаг #1 уже готов), установка/починка — LLM через mcp-gentoo.
Сейчас манифесты пакетов размазаны по трём местам (inline `package:` в ~42 ролях,
`merged_vars.portage.packages`, Windows-ветка), а установка идёт через `portage_package`
(emerge из Ansible) — это прямо противоречит разделению ответственности. Нужен единый
репозиторный манифест в трёх слоях и проверка через `portage_state`, видимая в `--check`.

## What Changes

- **Трёхслойный манифест пакетов** (формат записей — текущий: `name`, `use.enabled/disabled`,
  `unstable`, `x86_as_amd64`, `state`):
  - `packages` — голый ключ в `defaults` роли (зависимости роли, role-local);
  - `host_packages` — в `host_vars/<host>` (мелкие инструменты хоста);
  - `group_packages` — в `group_vars/<group>` (инструменты группы);
  - `host_packages`/`group_packages` по умолчанию пустые (фильтры `| default([])`; пусто ≠ ошибка).
- **`play.yaml`** — универсальный плейбук (`hosts: all`, рядом с `deploy-*.yaml`): стартовый
  шаг проверяет `group_packages + host_packages` модуём `portage_state`
  (не-gentoo хосты пропускаются, пусто → 0 итераций → pass, drift → fail).
  Область прогона = `--limit` + `--tags`.
- **~42 роли**: inline-объявления `package:`/loop-списки мигрируют в `packages:`defaults роли;
  задачи установки заменяются задачами проверки через общий
  `roles/portage/tasks/check_packages.yaml` (tag `packages` сохраняется).
- **Роль `portage`**: `merged_vars.portage.packages` → голый `packages:` в defaults роли +
  self-check; цикл установки удалён из `roles/portage/tasks/main.yaml`.
- **Роль `packages`**: gentoo-ветка удалена; `{ role: packages }` убран из
  `deploy-gate.yaml`, `deploy-linux-servers.yaml`, `deploy-linux-workstations.yaml`;
  Windows-ветка (chocolatey, `merged_vars.windows.packages`) остаётся без изменений.
  13 «полезных пакетов» (второй источник union'а `merged_vars.portage.packages`)
  перенесены в `group_packages` группы gentoo (решение D9).
- **BREAKING** — Ansible больше не устанавливает пакеты: удаляются
  `library/portage_package.py`, `tests/test_portage_package.py`,
  `roles/portage/tasks/install_package.yaml` и все их потребители. Установка/починка —
  только через mcp-gentoo (LLM, по разрешению оператора).
- Временныйaccepted-шум: голый `packages:` в defaults ~40 ролей даст merged_vars-plugin
  warning'и о коллизиях ключа и union `merged_vars.packages`; плагин не правится —
  merged_vars сносится целиком на шаге #4.

## Capabilities

### New Capabilities

- `system/package-manifest`: структура трёхслойного манифеста пакетов (role defaults /
  group_vars / host_vars), семантика проверки через `portage_state` (drift роняет прогон,
  пустые списки — pass), стартовый шаг `play.yaml` и разделение «Ansible — детектор,
  mcp-gentoo — исправитель».

### Modified Capabilities

- нет. `system/portage` сознательно не изменяется: снятие требований установки пакетов и
  рендера make.conf — отдельный change #3 (`system/portage rewrite`), следующий сразу за этим.
  `inventory/merged-vars` не меняется (плагин не трогаем).

## Impact

- **Код**: ~42 роли (`tasks/*` + новые/дополненные `defaults/main.yaml`), новый `play.yaml`,
  `roles/portage`, `roles/packages`, `deploy-gate.yaml`, `deploy-linux-servers.yaml`,
  `deploy-linux-workstations.yaml`; удаление `library/portage_package.py` (448 строк),
  `tests/test_portage_package.py`, `roles/portage/tasks/install_package.yaml`.
- **Хосты**: во время change'а — НИЧЕГО (жёсткое правило периода переделки: только
  `--check`/read-only; правило действует до завершения шагов #1–#5, не после этого change'а).
  После change'а у Ansible нет ни одной мутации пакетного состояния.
- **Согласованность spec/код**: до change'а #3 spec `system/portage` будет описывать
  удалённый модуль `portage_package` (известный временный разрыв, принимается осознанно).
- **Проверка**: `python3 -m unittest discover -s tests`;
  `ansible-playbook play.yaml --check --limit <gentoo-хост>`; golden-сравнение
  `dump-merged-vars.yaml` до/после (ожидаемый diff: исчезновение `portage.packages`,
  временный union `packages` + warning'и плагина).
- **Открытые вопросы TODO, решённые внутри change'а**: формат записей — без явного `keyword`
  (остаётся пара `unstable`/`x86_as_amd64`); аддитивность `group_packages` между группами —
  не реализуется (нативный precedence, одна переменная на группу; вернёмся по факту).