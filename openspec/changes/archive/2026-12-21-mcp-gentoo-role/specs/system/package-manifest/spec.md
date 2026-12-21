# Spec Delta

## MODIFIED Requirements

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