# Proposal

## Why

Observer-апстрим переписан (пакет `src/observer`, Jinja2-шаблоны с цепочкой fallback, мультимод-батчинг telegram, новая схема конфига — ключ `positions_file` удалён) и упакован в оверлей babylon_5: live-ebuild `app-admin/observer-9999`, компаньоны `acct-user/observer` / `acct-group/observer`, systemd-юнит, конфиг с placeholder-токеном. Роль `observer` в репозитории устарела по всем пунктам: git clone в `/opt/observer` (апстримного `observer.py` в корне репозитория больше нет — следующий clone уронит юнит), пользователь `observer` создаётся ролью с членством в группе `root`, юнит в `/etc/systemd/system` затеняет пакетный, 23 шаблона в мёртвом формате `{$var}`, манифест — голые dev-python-пакеты вместо `app-admin/observer`. Нужен переход на установку из ebuild.

## What Changes

- **Перепалка `roles/observer`**: манифест `app-admin/observer` (live-ebuild: `check_keyword: false`, assert USE `systemd`) вместо четырёх dev-python-записей; удаление создания пользователя (`system_user`), git clone, создания каталогов и юнита (`systemd_unit`) — всё это теперь поставляет пакет; роль приводит пакетный юнит к enabled+started и перезапускает его handler'ом при смене конфига.
- **BREAKING — миграционный снос legacy на хостах** (guard: shell пользователя `/bin/false`): stop+disable старого сервиса, удаление `/etc/systemd/system/observer.service` + daemon-reload, `userdel observer` + `groupdel observer`, `rm -rf /opt/observer`, `rm -rf /var/lib/observer`. Пользователь удаляется ДО emerge: `acct-user` существующего пользователя не трогает (eclass, строка «Not touching existing user»), иначе root-группа и shell `/bin/false` переживут миграцию. Старый `/var/lib/observer` затирается: session state старого формата несовместим, пакет recre-ит каталог (keepdir + fowners).
- **Конфиг** (`config.yaml.j2`): новая схема — пул токенов telegram `[logger, alerter]` (round-robin, чат `log` один), `storage_folder: /var/lib/observer/storage`, без `positions_file`, мёртвый блок proxy (переменная `observer_proxy` не определена нигде) удалён; права 0640 `observer:observer` (в файле токены); задача template под `no_log`, чтобы токены не утекали в check/diff-вывод. `ipv4`-ключ в output.telegram отсутствует (апстрим упразднил опцию — change `preferred-ip-protocol`, 2026-12-24: `preferred_protocol` default `ipv6` — IPv6 первым, IPv4 fallback; решение оператора 2026-12-24).
- **Дополнительные группы пользователя из Ansible** (решение оператора 2026-12-24): роль идемпотентно включает observer в `observer_extra_groups` (по умолчанию `portage`) после проверки пакета — пользователя при merge создаёт пакет и существующих не трогает, поэтому группы зона Ansible; `portage` функционально нужен logfile-правилам (`/var/log/emerge*.log` — `portage:portage` 660).
- **Шаблоны**: 21 rule-шаблон `.tpl` → `.j2` (конвертация 1:1 по смыслу: `{$x}` → `{{ x }}`, `{include default_footer}` → `{% include "default_footer" %}`, `timestamp` теперь datetime → `timestamp.strftime(...)`); роль хранит свой `default_footer.j2` (старый облик `🕰 timestamp` + `💻 host`, перекрывает пакетный `▶◀` через CONFIG_PROTECT); `default.tpl` и `timestamp.tpl` удаляются — пакетные `default.j2` / `default_header.j2` их покрывают.
- **`deploy-ai.yaml`**: добавление роли observer (у ai пути доставки не было — хост разведён вне ansible) и `vars_files` (`vars/vault.yaml`, `vars/telegram.yaml`) — без них шаблон конфига не отрендерится.
- **Ранбук миграции** хостов spc, gate, ai: три шага на хост — apply с cleanup-задачами (закономерно краснеет на manifest-check «пакет не установлен» — это сигнал идти на bootstrap) → bootstrap через mcp-gentoo (оверлей + `=app-admin/observer **` + emerge) → полный apply; перед каждым apply check-first (`--check --diff`) и явное разрешение оператора.

## Capabilities

### New Capabilities

- `system/observer`: модель развёртывания сервиса observer — установка live-ebuild'ом из оверлея babylon_5 (роль — read-only детектор drift, установка через mcp-gentoo), жизненный цикл пакетного systemd-юнита, миграционный снос legacy-установки (git clone, пользователь, юнит, state), конфигурация с пулом telegram-токенов из vault (0640, no_log), Jinja2-шаблоны в собственности роли.

### Modified Capabilities

<!-- пусто: system/package-manifest уже поддерживает check_keyword: false для live-ebuild'ов
     (запись в точности наш случай); secrets/vault-handling — новых секретов не заводится,
     telegram_secrets.logger_bot_token / alerter_bot_token уже лежат в vault;
     system/mcp-gentoo не меняется — bootstrap пакета идёт через его инфраструктуру,
     но его own spec-требования не затрагиваются. -->

## Impact

- `roles/observer/` — tasks, defaults, handlers, шаблоны (21 конвертация + `default_footer.j2` + `config.yaml.j2`)
- `deploy-ai.yaml` — роль observer + vars_files; `deploy-gate.yaml` / `deploy-linux-workstations.yaml` не меняются (роль уже в списках)
- Хосты spc, gate, ai: simples-даун observer на время миграции (между cleanup и полным apply); пользователь/группа observer пересоздаются с новыми динамическими id, членство в `root` снимается; `portage` — функциональное членство, возвращается задачей роли (доп. группы, решение оператора 2026-12-24)
- Предусловие на всех трёх хостах: оверлей babylon_5 в `/etc/portage/repos.conf` (домен MCP — проверить на cephos-подобных «не-MCP» хостах не требуется, они вне скоупа); установка пакета — только через mcp-gentoo (AGENTS.md правила 1, 4)
- Остальные хосты плей (cephos-*, eee-linux, dlb, spc-qemu-br) вне скоупа: при будущих прогонах их плей они пройдут ту же трёхшаговую миграцию, guard'ы делают её безопасной и self-healing
- Без изменений: `vars/telegram.yaml` (оба бота и чат уже определены), `host_vars/gate/observer.yaml` (dhcpd-правила + grafana-listener), фрагменты `observer_journald` / `observer_logfile` в group_vars