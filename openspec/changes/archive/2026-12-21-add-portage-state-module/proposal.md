# Proposal

## Why

В целевой модели (LLM-управление инфраструктурой, см. `TODO.md`) установка/удаление пакетов и
portage-конфиг ведёт LLM через **mcp-gentoo** (MCP), а Ansible пакеты не ставит. Но Ansible по-прежнему
должен **проверять**, что хост соответствует манифесту пакетов — «пакет установлен, с нужными USE и
keyword» — как check-first guard перед выкаткой конфигов и как детектор drift.

Сейчас единственный portage-модуль (`portage_package`) только **устанавливает** (пишет `package.use`/
`accept_keywords`, запускает `emerge`). Read-only проверки состояния пакета в репозитории нет. Этот
change создаёт такой проверочный модуль — `portage_state` — ядро миграции (шаг #1 плана в `TODO.md`).

## What Changes

- Новый **read-only** модуль `portage_state`: по атому пакета и желаемому состоянию (`use.enabled` /
  `use.disabled`, keyword через `unstable` / `x86_as_amd64`, `state: present|absent`) проверяет, что
  **установленный** пакет соответствует:
  - установлен ли атом (vdb);
  - совпадает ли **собранный** USE (vdb `USE`) с требуемым (дельта enabled/disabled);
  - та ли версия/keyword (vdb `KEYWORDS` против ожидаемого keyword).
- Возвращает **структурированный drift-отчёт** (`matches`, `installed`, `version`, `built_use`,
  `use_drift`, `keyword_expected`, `installed_keywords`, `drift[]`, `msg`) — по нему вызывающая сторона
  (задача `assert`/`failed_when`) роняет прогон при расхождении.
- `supports_check_mode=True`; модуль read-only → ведёт себя одинаково в `--check` и в apply, drift
  выявляется в обоих режимах (проверка «явно видна в check»).
- Переиспользует чистые функции `portage_package` (`host_arch`, `keyword_line`) и паттерн
  «чистые функции + юнит-тесты без реального portage».
- Новые тесты `tests/test_portage_state.py`.

**Граница change'а (вне scope):** модуль **не** подключается к ролям и `play.yaml`, **не** удаляет
`portage_package` (установка) и не вводит `host_packages`/`group_packages`. Подключение и миграция —
следующие шаги (#2 `package-manifest`); пересмотр требований установки/make.conf в `system/portage` —
шаг #3.

## Capabilities

### New Capabilities

(нет — новая capability не вводится; проверка дополняет существующее управление portage)

### Modified Capabilities

- `system/portage`: добавляются требования к проверочному модулю `portage_state` — контракт
  «пакет установлен с нужными USE/keyword» (installed + built USE + keyword), read-only, нативный
  check_mode, структурированный drift-отчёт. Существующие требования (make.conf, установка через
  `portage_package`, `package.use`, логи emerge) **не изменяются** — их пересмотр вынесен в шаг #3.

## Impact

- Новые файлы: `library/portage_state.py`, `tests/test_portage_state.py`.
- Переиспользование чистых функций из `library/portage_package.py` (`host_arch`, `keyword_line`) —
  копированием в новый модуль ( Ansible-модули самодостаточны и выполняются на цели).
- Без изменений ролей/плейбуков/inventory/vars на этом шаге (модуль пока не вызывается).
- Downstream: шаг #2 (`package-manifest`) подключит `portage_state` в `play.yaml` и в check-задачи ролей.