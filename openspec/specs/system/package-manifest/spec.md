# system/package-manifest Specification

## Purpose

Трёхслойный манифест пакетов в репозитории (role defaults / group_vars / host_vars) и его проверка: Ansible — детектор drift'а через модуль `portage_state`, установка и починка — через mcp-gentoo. Определяет структуру манифеста, места и семантику проверок (drift роняет прогон, пустые списки — pass) и универсальный плейбук `play.yaml` как точку входа.

## Requirements

### Requirement: Манифест пакетов трёхслойный в репозитории

Желаемое состояние пакетов SHALL храниться в репозитории в трёх слоях: зависимости роли — голый ключ `packages` в `defaults` роли; инструменты хоста — `host_packages` в `host_vars/<host>`; инструменты группы — `group_packages` в `group_vars/<group>`. Слои group/host голого `packages` SHALL NOT определять. Формат записи: `name` (`category/package`), опционально `state` (`present`|`absent`, по умолчанию `present`), `use: {enabled, disabled}`, `unstable`, `x86_as_amd64`, `check_keyword` (опционально, по умолчанию `yes`; для live-ebuild'ов с `KEYWORDS=""` SHALL ставиться в `false` — keyword-семантика неприменима, сверка дала бы ложный drift).

#### Scenario: Зависимость роли

- **WHEN** роль для работы требует пакет (например bind — `net-dns/bind` с USE `dlz, geoip, json, xml`)
- **THEN** запись живёт в голом `packages` defaults этой роли, а задачи роли проверяют именно этот список

#### Scenario: Инструмент хоста

- **WHEN** хосту нужен пакет-инструмент, не требующий настройки (например pydf, nvtop)
- **THEN** запись живёт в `host_packages` файла `host_vars/<host>`

#### Scenario: Инструмент группы

- **WHEN** группе хостов нужен общий инструмент (например htop)
- **THEN** запись живёт в `group_packages` файла `group_vars/<group>`

#### Scenario: Нестабильная версия и keyword-исключение

- **WHEN** запись требует нестабильный keyword или amd64-keyword на x86-хосте (как telegraf)
- **THEN** формат полей `unstable`/`x86_as_amd64` покрывает ожидание без явного поля `keyword`

#### Scenario: Запись live-ebuild

- **WHEN** в манифесте требуется live-ebuild пакет (`KEYWORDS=""`, например `app-admin/mcp-gentoo`, устанавливаемый через accept_keywords `**`)
- **THEN** запись содержит `check_keyword: false`, и проверка контролирует установленность и USE без сверки keyword

### Requirement: Пустой список пакетов проходит проверку

`host_packages` и `group_packages` SHALL по умолчанию считаться пустыми: если переменная не определена или список пуст, проверка пакетов SHALL проходить (0 итераций). Пустой список НЕ является ошибкой.

#### Scenario: Переменные нет

- **WHEN** у хоста не определены ни `host_packages`, ни `group_packages`
- **THEN** стартовый шаг проверки пакетов завершается без падения прогона

#### Scenario: Список явно пуст

- **WHEN** `group_packages` задан явным пустым списком `[]`
- **THEN** проверка проходит так же, как при отсутствующей переменной

### Requirement: play.yaml проверяет пакеты хоста и группы

`play.yaml` (плейбук с `hosts: all`, в корне репозитория рядом с `deploy-*.yaml`) SHALL содержать стартовый шаг, который на Gentoo-хостах (`ansible_os_family == 'Gentoo'`) проверяет объединение `group_packages` и `host_packages` модуём `portage_state`; обнаруженный drift SHALL ронять прогон с отчётом о расхождении. Не-gentoo хосты SHALL пропускать шаг. Область прогона SHALL задаваться `--limit` и `--tags`; плейбук SHALL NOT требовать vault-переменных.

#### Scenario: Проверочный прогон по хосту

- **WHEN** выполнен `ansible-playbook play.yaml --check --limit <gentoo-хост>`
- **THEN** стартовый шаг проверяет все записи `host_packages` и `group_packages` этого хоста модуём `portage_state`

#### Scenario: Drift роняет прогон

- **WHEN** один из пакетов хоста не соответствует манифесту (не установлен, USE/keyword расходятся)
- **THEN** прогон завершается ошибкой с отчётом drift'а; починка выполняется вне Ansible (mcp-gentoo)

#### Scenario: Не-gentoo хост пропускается

- **WHEN** прогон нацелен на хост не из семейства Gentoo (Windows, Android, Mikrotik)
- **THEN** шаг проверки пакетов пропускается, прогон не падает из-за отсутствия пакетов

### Requirement: Роль проверяет свои пакеты внутри роли

Каждая роль, объявившая `packages` в defaults, SHALL проверять все свои записи модуём `portage_state` внутри собственных задач и SHALL ронять прогон при drift. Задачи проверки SHALL быть помечены тегом `packages`. Проверка read-only: вердикт SHALL быть одинаковым под `--check` и в apply-режиме (модуль выполняется нативно в check-режиме, не пропускается).

#### Scenario: Пакет соответствует манифесту

- **WHEN** задача проверки роли выполняется и пакет установлен с требуемыми USE и keyword
- **THEN** прогон продолжается без ошибки

#### Scenario: USE-drift обнаружен

- **WHEN** пакет собран не с тем USE, который требует манифест роли
- **THEN** прогон завершается ошибкой с указанием расходящихся флагов

#### Scenario: Проверка по тегу

- **WHEN** прогон выполняется с `--tags packages`
- **THEN** задачи проверки пакетов ролей выполняются (тег сохранён при миграции с задач установки)

#### Scenario: Прогон в check-режиме

- **WHEN** прогон роли выполнен с `--check`
- **THEN** задачи `portage_state` выполняются нативно (не skipped) и дают тот же вердикт, что и в apply

### Requirement: Ansible — детектор состояния пакетов, не установщик

В области манифеста пакетов Ansible SHALL только проверять состояние пакетов (`portage_state`): в репозитории SHALL NOT оставаться задач установки/удаления пакетов (`emerge`, модуль `portage_package`, задачи `install_package`). Установка и починка пакетов SHALL выполняться через mcp-gentoo (LLM) с разрешения оператора.

#### Scenario: Мёртвый установщик удалён

- **WHEN** репозиторий исследуется после change'а
- **THEN** ни один playbook/роль не вызывает модуль установки пакетов, а `library/portage_package.py` и `roles/portage/tasks/install_package.yaml` отсутствуют

#### Scenario: Drift чинится вне Ansible

- **WHEN** проверка обнаружила drift пакета
- **THEN** Ansible-прогон падает, а установка/пересборка выполняется через mcp-gentoo по разрешению оператора, после чего повторный `--check` проходит
