# Proposal

## Why

mcp-gentoo на хостах spc/ai развёрнут вручную: конфиг `/etc/portage/mcp-gentoo.toml` и
сервис живут вне контроля repo, желаемый USE пакета нигде не зафиксирован (фактически
spc собран без `smartctl`, ai — без `usb`, `smartctl`, `btrfs`), дрейф невидим. Это шаг
№6 плана LLM-миграции (TODO.md): закрепить деплой MCP-сервера за Ansible — конфиг из
repo-шаблона, токен из vault, сервис как код — и включить сам пакет в стандартный
check-first workflow: проверка явно сообщает о проблеме с пакетом, чинит её LLM через
mcp-gentoo (MCP), а не Ansible.

## What Changes

- **Новая роль `mcp-gentoo`** (tags `mcp_gentoo`):
  - проверка состояния пакета через стандартный модуль `portage_state`
    (источник правды — запись в `packages` defaults роли): не установлен или
    USE-дрейф → падение
    прогона с явно читаемой ошибкой; установка/починка — вне Ansible (через MCP,
    по разрешению оператора);
  - рендер полного `/etc/portage/mcp-gentoo.toml` из repo-шаблона (строгая валидация
    ADR 0033: все 13 секций / 52 ключа обязательны): `[server].host` = имя bind-интерфейса
    (переменная роли, default `internal_0`), `[server].token` = `mcp_gentoo[inventory_hostname]`
    из `vars/vault.yaml`, mode `0600`;
  - systemd-сервис `mcp-gentoo`: `enabled=yes`, `state=started`; handler restart при
    изменении конфига.
  - Ansible пакет НЕ устанавливает (spec `system/package-manifest`, `workflow/llm-operations`).
- **Модуль `portage_state`**: новый опциональный параметр `check_keyword` (default `yes`) —
  для live-ebuild'ов (`KEYWORDS=""`, установка через `**`) keyword-проверка отключается;
  проброс поля в `roles/portage/tasks/check_packages.yaml`; тесты `tests/test_portage_state.py`.
- **`roles/mcp-gentoo/defaults/main.yaml`**: запись `packages` — зависимость
  роли `=app-admin/mcp-gentoo-9999` с `use: {enabled: [usb, smartctl, btrfs]}`
  и `check_keyword: false` (конвенция трёхслойного манифеста: зависимость роли —
  голый `packages` в defaults, проверяется внутри роли; host_vars не участвуют).
  USE — требование оператора: usb+smartctl всем, btrfs — где есть btrfs (root-fs
  обоих хостов — btrfs).
- **`play.yaml`**: встраивание роли через `include_role` после стартового шага проверки
  пакетов (порядок «check-first» сохраняется), guard — inventory-группа `mcp_gentoo`.
  Сам `play.yaml` остаётся без vault-переменных (требование `system/package-manifest`);
  vault (`vars/vault.yaml`) роль загружает внутри себя через `include_vars`.
- **`inventory.ini`**: новая группа `[mcp_gentoo]` = spc, ai (gate/eee-linux войдут позже —
  после bootstrap и добавления токенов в vault).
- **Контрольная точка workflow**: после полного создания роли и её встраивания в ansible —
  остановка и вызов оператора на просмотр результата (до apply и до починки пакетов через MCP).
- **Не входит в scope**: установка/обновление пакета (домен MCP/LLM); хосты gate/eee-linux;
  `protected_paths` (остаётся default `[]` — правило действует на уровне политики,
  `workflow/llm-operations` это допускает); осиротевший `/var/db/repos/babylon_5` на ai
  (домен MCP/portage-конфига); `opencode.json` на control-machine (ручная синхронизация
  токенов при ротации).

## Capabilities

### New Capabilities

- `system/mcp-gentoo`: контракт деплоя MCP-сервера gentoo-пакетных операций на хостах —
  конфиг из repo-шаблона как источник правды, bearer-токен из vault, bind-интерфейс
  переменной, systemd-сервис под управлением Ansible, внятное падение при проблеме с
  пакетом (починка — через MCP), встраивание в `play.yaml` с guard по inventory-группе.

### Modified Capabilities

- `system/package-manifest`: формат записи манифеста — опциональное поле `check_keyword`
  для live-ebuild'ов, у которых keyword-семантика неприменима (`KEYWORDS=""`).

## Impact

- **Код**: `library/portage_state.py`, `roles/portage/tasks/check_packages.yaml`,
  `tests/test_portage_state.py`, `play.yaml`, `inventory.ini`,
  новая директория `roles/mcp-gentoo/`.
- **Хосты**: в период переделки — только `--check` (временное правило AGENTS.md).
  Ожидаемый результат нового check'а на момент включения: USE-дрейф на spc (нет `smartctl`)
  и ai (нет `usb`, `smartctl`, `btrfs`) — это и есть штатная ситуация workflow
  «check упал → LLM починил через MCP → check прошёл»; починка = мутация хостов,
  требует явного разрешения оператора.
- **Секреты**: токены уже лежат в `vars/vault.yaml` (`mcp_gentoo: {spc, ai}`) — новых
  секретов change не создаёт; роЛЬ читает vault только в задачах своей роли.
- **Соседние спеки**: `workflow/llm-operations` — без изменений (technical enforcement
  через `protected_paths` откладывается, правило остаётся на уровне политики);
  `system/portage` — без изменений (роль пишет только свой конфиг `mcp-gentoo.toml`,
  portage-конфиг не трогает); `secrets/vault-handling` — соблюдается.