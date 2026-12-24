# system/observer Specification

## Purpose

Модель развёртывания и жизненного цикла сервиса observer на хостах домашней инфраструктуры: установка live-ebuild'ом `app-admin/observer` из оверлея babylon_5 (роль — read-only детектор drift), миграционный снос legacy-установки, конфигурация с пулом telegram-токенов из vault, Jinja2-шаблоны в собственности роли и пакетный systemd-юнит.

## Requirements

### Requirement: Пакет ставится из оверлея, роль — детектор drift

Программный observer SHALL ставиться пакетом `app-admin/observer` (live-ebuild оверлея babylon_5); установка и починка — только через mcp-gentoo с разрешения оператора. Роль SHALL проверять манифестом (`check_keyword: false` — keyword-семантика live-ebuild'ов неприменима; USE `systemd` включён) только состояние установленности и MUST NOT устанавливать, пересобирать пакет или клонировать исходники. Drift SHALL ронять прогон читаемым отчётом.

#### Scenario: Пакет установлен корректно

- **WHEN** прогон роли на хосте, где `app-admin/observer` установлен с USE `systemd`
- **THEN** manifest-проходит, прогон продолжает работу

#### Scenario: Drift роняет прогон

- **WHEN** прогон роли на хосте, где пакет отсутствует или USE `systemd` выключен
- **THEN** прогон падает на assert с отчётом о drift; установка — только через mcp-gentoo

#### Scenario: Ложный drift по keyword не формируется

- **WHEN** manifest-проверка обрабатывает live-ebuild с `KEYWORDS=""`
- **THEN** keyword-сверка не выполняется (`check_keyword: false`), drift по keyword не сообщается

### Requirement: Миграционный снос legacy-установки

На хостах с legacy-установкой (пользователь `observer` существует с shell `/bin/false`) роль SHALL до перехода на пакет выполнить: stop+disable старого сервиса, удаление `/etc/systemd/system/observer.service`, daemon-reload, удаление пользователя и группы `observer`, удаление `/opt/observer` и `/var/lib/observer`. Guard по shell `/bin/false` SHALL делать снос no-op на хостах без legacy, включая хосты, где пользователь уже создан `acct-user` (shell `/sbin/nologin`).

#### Scenario: Снос на legacy-хосте

- **WHEN** apply роли на хосте со старым пользователем observer (shell `/bin/false`, группы root/portage/systemd-journal)
- **THEN** старый сервис остановлен и отключён, его юнит удалён, пользователь и группа удалены, `/opt/observer` и `/var/lib/observer` стёрты

#### Scenario: Повторный прогон и хосты без legacy

- **WHEN** apply роли на хосте, где пользователя с shell `/bin/false` нет (свежий хост или прогон после сноса)
- **THEN** задачи сноса пропущены; пользователь, созданный `acct-user`, сносом не удаляется и не пересоздаётся

#### Scenario: Снос завершён, пакета ещё нет

- **WHEN** apply отработал снос на хосте, где `app-admin/observer` ещё не установлен
- **THEN** прогон закономерно падает на manifest-check — это сигнал выполнить bootstrap пакета через mcp-gentoo и повторить apply

### Requirement: Дополнительные группы пользователя ведёт роль

Пользователь `observer` создаётся пакетом при merge; роль SHALL после проверки пакета идемпотентно обеспечивать членство пользователя в дополнительных группах (`observer_extra_groups`, по умолчанию `portage`) и MUST NOT пересоздавать пользователя. Членство в `portage` функционально необходимо logfile-правилам доставки: `/var/log/emerge*.log` — `portage:portage` с правами 660.

#### Scenario: Пользователь получает дополнительные группы

- **WHEN** apply роли на хосте с установленным пакетом
- **THEN** пользователь observer входит во все группы из `observer_extra_groups`; при повторном прогоне задача не сообщает изменений

#### Scenario: Без пакета пользователь не создаётся

- **WHEN** `app-admin/observer` не установлен (прогон падает на manifest-check)
- **THEN** роль не создаёт пользователя и не добавляет группы — задача групп недосягама после manifest-check

### Requirement: Конфигурация сервиса рендерится ролью из repo-шаблона

Роль SHALL рендерить `/etc/observer/config.yaml` из repo-шаблона: пул telegram-токенов (logger и alerter из vault) с единственным target'ом `Observers` на чат `log` из vault; абсолютные пути state (`/var/lib/observer/storage`) и шаблонов (`/etc/observer/templates`); ключ `positions_file` не используется — позиции logfile хранит сам сервис в каталоге state. При изменении конфигурации handler SHALL перезапускать сервис observer.

#### Scenario: Рендер конфигурации

- **WHEN** apply роли на хосте с установленным пакетом
- **THEN** `/etc/observer/config.yaml` содержит пул токенов, target `Observers` с чатом из vault и абсолютные пути state/шаблонов

#### Scenario: Смена конфига перезапускает сервис

- **WHEN** отрендеренный конфиг изменился по сравнению с предыдущим применением
- **THEN** handler перезапускает сервис observer

### Requirement: Секреты конфигурации защищены

Отрендеренная конфигурация содержит telegram-токены из vault: файл SHALL иметь права 0640 и владельца `observer:observer`, а задача рендера SHALL выполняться под `no_log` — значения токенов MUST NOT попадать в вывод check/diff и логи прогона.

#### Scenario: Права и владелец конфига

- **WHEN** apply роли отрендерил `/etc/observer/config.yaml`
- **THEN** права файла 0640, владелец `observer:observer`

#### Scenario: Секреты не утекают в вывод

- **WHEN** выполняется `--check --diff` или apply роли
- **THEN** вывод прогона не содержит значений telegram-токенов

### Requirement: Шаблоны доставки в Jinja2, footer в собственности роли

Роль SHALL развернуть в `/etc/observer/templates/` Jinja2-шаблоны `telegram/<rule>.j2` для всех правил доставки journald и logfile, генерируемых из фрагментов group_vars/host_vars. Роль SHALL владеть `default_footer.j2` — подвалом с меткой времени и именем хоста; глобальные шаблоны `default.j2` и `default_header.j2` роль не перекрывает — они идут из пакета. Событие правила без собственного шаблона SHALL рендериться пакетным `default.j2` (цепочка fallback апстрима).

#### Scenario: Шаблоны правил развернуты

- **WHEN** apply роли на хосте
- **THEN** для каждого правила из `observer_journald` (+`observer_journald_extra`), `observer_logfile` существует `telegram/<rule>.j2` в Jinja2-синтаксисе; шаблоны в мёртвом формате `.tpl` отсутствуют

#### Scenario: Fallback на пакетный default

- **WHEN** событие пришло по правилу без собственного шаблона
- **THEN** сообщение рендерится глобальным `default.j2` пакета (timestamp + `_all_`)

#### Scenario: Облик подвала сохранён

- **WHEN** уведомление доставляется в telegram
- **THEN** его подвал содержит метку времени и имя хоста (облик legacy-footer'а, не минимальный `▶◀` пакета)

### Requirement: Жизненный цикл пакетного юнита

Сервис observer SHALL работать под systemd-юнитом пакета (`/usr/lib/systemd/system/observer.service`, устанавливается при USE `systemd`). Роль MUST NOT создавать собственный юнит и SHALL приводить пакетный к `enabled` + `started`. Юнит-заместитель в `/etc/systemd/system/observer.service` MUST NOT существовать — `/etc` приоритетнее `/usr/lib`, живой заместитель затеняет пакетный юнит.

#### Scenario: Сервис работает из пакетного юнита

- **WHEN** полный apply роли завершён на хосте с установленным пакетом
- **THEN** сервис observer active, enabled при загрузке, юнит — из `/usr/lib/systemd/system/`

#### Scenario: Заместитель отсутствует

- **WHEN** после apply проверяется наличие `/etc/systemd/system/observer.service`
- **THEN** файл отсутствует (legacy удалён сносом, роль его не создаёт)

### Requirement: Точечная доставка роли на хосты скоупа

Роль observer SHALL быть доступна для точечного деплоя (`--limit <хост> --tags observer`) на хостах spc (`deploy-linux-workstations.yaml`), gate (`deploy-gate.yaml`) и ai (`deploy-ai.yaml`). `deploy-ai.yaml` SHALL объявлять `vars_files` роли (`vars/vault.yaml`, `vars/telegram.yaml`) — без них конфиг на ai не рендерится; переменная `network` для правила `interface_status` приходит из `host_vars/ai/network.yaml` и уже определена.

#### Scenario: Деплой на ai

- **WHEN** `deploy-ai.yaml` прогоняется с `--limit ai --tags observer`
- **THEN** vars_files загружены, конфиг рендерится без ошибок неопределённых переменных

#### Scenario: Плей не меняются для spc и gate

- **WHEN** роль observer прогоняется через `deploy-linux-workstations.yaml` (spc) или `deploy-gate.yaml` (gate)
- **THEN** списки ролей плейбуков не изменены — роль уже входит в их состав с тегом observer