# Полный ревью кода — home-it (2026-11-30)

Ревью репозитория Ansible домашней инфраструктуры: 937 отслеживаемых файлов, 76 ролей, 16 плейбуков,
Ansible core 2.19. Режим: только чтение. Метод: статический анализ (синтаксис, grep/yaml-сканы,
ansible-inventory), глобальный слой — вручную; роли — шестью параллельными ревью-проходами.

Статус: **завершено** — глобальный слой + 7 секций ролей (A–G) + итоговая сводка.

Обозначения серьёзности:
- **CRITICAL** — риск падения/поломки хоста или утечки секретов;
- **HIGH** — реальная ошибка или дыра, сработает при типичном сценарии;
- **MEDIUM** — антипаттерн, неидемпотентность, скрытая логическая ошибка;
- **LOW** — стиль, гигиена репозитория.

---

## 1. Глобальный слой

### 1.0 Что проверено и чисто

- `ansible-playbook --syntax-check` — все 16 плейбуков проходят.
- `python3 -m unittest discover -s tests` — 76 тестов, OK (покрыты merged_vars, portage_package, secret policy).
- `vars/vault.yaml` в рабочем дереве зашифрован (`$ANSIBLE_VAULT;1.1;AES256`), `.vault-password` в `.gitignore`,
  в индексе git не отслеживается; `hooks/pre-commit` вызывает проверку секрет-политики. Нарушений секрет-политики нет.
- Открытых текстовых паролей/токенов в group_vars/, host_vars/, ролях не найдено — все ссылки идут через `*_secrets.*` из vault.
- Tab-символов в YAML нет; `.pyc/__pycache__` в git не попали.

### 1.1 CRITICAL

**`ansible.cfg:[ssh_connection]` — `StrictHostKeyChecking=no` + `ForwardAgent=yes` (на все 104 хоста).**
Agent forwarding включён для всех соединений, включая IoT-розетки, камеры, Android-планшеты и Windows-машину
с winrm-портом. Любой скомпрометированный хост получает доступ к приватным ключам ssh-агента управления всей
инфраструктурой (включая gate). Плюс `StrictHostKeyChecking=no` отключает защиту от MITM на тех путях, где
known_hosts не заполнен.
*Исправление:* убрать `ForwardAgent`, для взаимных доверенных hops использовать `ProxyJump`; включить
accept-new/add-host-keys для StrictHostKeyChecking.

**`gentoo-install.yaml:110-118` — `mkfs.btrfs ... --force` выполняется безусловно, без guard-задачи.**
Плейбук установки Gentoo: задача «Создание btrfs» форматирует разделы `--force` при каждом запуске, не только
при первичной установке (в отличие от parted-задач, защищённых `when: r_partitions_removed.changed`). Повторный
запуск против живой машины уничтожит RAID1-том root. `btrfs subvol create` (следующая задача) тоже без guard.
*Исправление:* поставить на обе задачи `when: disks_will_be_created | bool` (подтверждаемая переменная) или
`creates:`, либо вынести в отдельный «destructive» плейбук с `vars_prompt`-подтверждением.

### 1.2 HIGH

**`lookup_plugins/ship.py:20-38` — импорт плагина читает файл по относительному пути `open("vars/network.yaml")`.**
Данные сети (все IP из `query('ship', ...)`, т.е. фундамент inventory) зависят от CWD запуска. Из любого
другого каталога (`ansible-playbook /path/to/home-it/deploy-gate.yaml`) импорт упадёт с AnsibleError, причём
ошибка возникнет на этапе импорта плагина, до любых задач. Обработка `yaml.YAMLError` ограничена `print(exc)`
(уходит в stdout, не в лог ansible) и возвращает `None` → дальше падение с невнятным traceback.
Читается только top-level ключ `raw_home_networks` (`vars/network.yaml:52`) — второй источник правды рядом с
`networks:`, рассинхрон молча даст неверные адреса.
*Исправление:* резолвить путь от `os.getcwd()` не нужно — принимать путь через переменную/term или `os.environ`;
не глотать YAMLError; объединить raw/представленные сети в одном источнике.

**`dump-merged-vars.yaml:14-20` — дамп `merged_vars` пишется в world-readable файл.**
`merged_vars` содержит все переменные слоя group/host_vars; сам playbook подключает `vars/vault.yaml`
(секреты доступны в том же контексте), а результат пишется в `/tmp/merged-vars-*.json` с `mode: 0644`.
Секреты (пароли vault-переменных, если они попадут в merged-слой через host/group vars) останутся в /tmp в
открытом виде.
*Исправление:* `mode: 0600`, отдельный каталог с ограниченными правами, либо исключать ключи-секреты из дампа.

**`tools/remove-file-from-git-history.sh` — разрушительный скрипт без единой защиты.**
`git filter-branch` + `git push --force` на master без подтверждения, без проверки чистоты дерева, без
`--all` (теряет другие ветки), с захардкоженным `refs/original/refs/heads/master`. Скрипт сам сохраняет
удалённый файл обратно в working tree (`cat ${tmp_dir}/... > ${filename}`) — при случайном запуске без
аргумента `git rm --cached --ignore-unmatch ""` не удалит ничего, а force-push всё равно перепишет историю.
И главное: переписывание истории не отзывает попавший в git секрет (форки/кэш/другие клоны).
*Исправление:* заменить на `git filter-repo`, добавить confirm + `set -euo pipefail`, в README/AGENTS.md —
«секрет из истории = отозвать и перевыпустить».

**`group_vars/workstations_windows.yaml:4-5` — WinRM HTTP (5985) + NTLM, без TLS.**
Логин/пароль администратора Windows передаются NTLM по открытому HTTP в домашней сети (на которой висят
камеры/IoT — типичная первая точка компрометации). `ansible_ssh_port` — устаревший алиас, для winrm корректно
`ansible_port` (значение 5985 к тому же дефолт winrm).
*Исправление:* `ansible_winrm_transport: kerberos` или хотя бы `certificate`; 5986 + `ansible_winrm_server_cert_validation`.

**`inventory.ini` — `bolshakova-anya` одновременно в `[android]` и `[ios]`.**
Через merged_vars/роль firewall хост получает оба набора правил выхода в internet (android_* и ios_*), т.е.
удвоенную поверхность (5223/2195-2196/548/554/5353 + android 5228...). Одно из двух — лишнее.
*Исправление:* оставить фактическую группу платформы.

**`deploy-3dprint.yaml:2` — плейбук хостит `pi-camera-3dp`, которого нет в inventory** (syntax-check даёт
`Could not match supplied host pattern`). Playbook нерабочий (dead), но host_vars/pi-camera-3dp на 16КБ
поддерживается — видимость живности. Либо вернуть хост в inventory, либо архивировать плейбук+host_vars.

### 1.3 MEDIUM

**`ansible.cfg` — транспорт `scp_if_ssh = yes` + `transfer_method = scp`.**
scp-транспорт устарел (OpenSSH 9+ по умолчанию включает SFTP; поведение нестабильно), ansible 2.19 это
депретирует. Работает в связке с `pipelining=yes` странно для переноса файлов. *Исправление:* удалить обе
опции (дефолт — smart/piped+sftp).

**`ansible.cfg` — `vault_password_file = .vault-password` (относительный путь).**
Резолвится от CWD: `ansible-vault`/плейбук из другого каталога не найдёт пароль (та же болезнь, что у ship.py).
*Исправление:* абсолютный путь или `~/.config/ansible/vault-pass`.

**`portage-update.yaml:10-11` — `shell: layman -fS` без `changed_when`** → всегда changed; модуля для layman нет,
но `changed_when: false` или регистрация вывода обязательны. Плейбук при этом не подключает `vars_files` вообще
и не имеет тегов — против правила AGENTS.md о точечных прогонах удобно ложится, но факт.

**`deploy-nexus7-devices.yaml:22-35` — `apt: state: latest` + `autoremove/autoclean` каждый прогон.**
`state: latest` делает прогон неидемпотентным и незаметно обновляет пакеты на устройствах nexus7; для старых
устройств это риск молчащего обновления ядра/ network stack. *Исправление:* `state: present` / пинning версий.

**`state: latest` в ролях:** `roles/homed/tasks/{cloud,custom,web,zigbee}.yaml:6`,
`roles/packages/tasks/windows.yaml:5,13` — та же проблема неидемпотентности и незаметных апгрейдов
(детали по ролям — в секциях C/G).

**`roles/factorio/tasks/mod_install.yaml:84-85` — логин и токен mod-аккаунта в query-строке URL:**
`url: "https://mods.factorio.com/...?username={{ ... }}&token={{ lookup('file', login_key_file) }}"`.
URL с токеном попадает в stdout задачи, в `~/.ansible`-логи и потенциально в access-логи промежуточных узлов.
Задача не обёрнута в `no_log`. *Исправление:* заголовок `Authorization` + `no_log: true`.

**`handlers/motd.yaml`, `handlers/motd-worker.yaml` (+ `templates/default/`) — мёртвый код.**
Ни один плейбук не подключает корневые `handlers/`, ни одна задача не notify-ит `update motd`/`Making motd`.
*Исправление:* удалить или интегрировать явно.

**16 файлов host_vars для хостов, отсутствующих в inventory** (аккуратно: большинство — закомментированные в
inventory устройства): `ap-entrance, ap-hall-tplink, ap-tplink-tl-wdr4300, den-mac, elena-iphone-5, horse,
horse-max, horse-phone, phone-oleg-hammer, pi-camera-3dp, sdr, sheridan-nexus-5, windows-10-games, zel-mac,
zel-olga-phone, zigstar-home`. Mёртвый вес, поддерживается вручную. *Исправление:* снести или вести архив
отдельно.

**`.gitignore:8` — строка `plugins` игнорирует весь каталог `plugins/`.**
Это современный layout-плагин-каталог Ansible (plugins/lookup, plugins/vars, plugins/action). Сейчас там
только осколки старых `.pyc` (реальные плагины в `lookup_plugins/`, `vars_plugins/` — легаси-имена, working),
но если переезжать на канон布局 — код в `plugins/` молча не попадёт в git. Также `library/__pycache__/` не
попадает в git только благодаря `__pycache__/`; сам каталог-сирота `plugins/` лучше удалить.

**`vars_plugins/merged_vars.py` — role defaults подмешиваются всем хостам, независимо от применения ролей.**
`_get_roles_vars` мержит defaults **всех** ролей из `roles/` в `merged_vars` каждого хоста (later-wins по
алфавиту + warning). Следствия: (а) опечатка в имени ключа в одной роли перекрывает реальный конфиг другой;
(b) `merged_vars.<что-угодно>` кажется определённым, хотя роль не применялась — ошибки «роль не подключена»
превращаются в тихое применение чужих defaults; (c) кеширование FOUND/DATA поSignature — корректно в рамках
процесса, но правки vars на лету во время длинного прогона не подхватятся (мелочь). Архитектурно — это
осознанный механизм проекта (тесты есть, 32 шт.), поэтому MEDIUM, но collision-warning стоит сделать
блокирующим в CI.

**`clean-prometheus-metrics.yaml` — деструктивный вызов TSDB admin API без подтверждения и без URL-encoding.**
`match[]={{ metric }}` принимает ввод с клавиатуры: `metric='{__name__=~".+"}'` удалит всё; `when: metric is
defined` не защищает (vars_prompt всегда определяет). Админ-API gate'а должен быть под localhost/firewall —
проверить. *Исправление:* `uri | urlencode`, подтверждение, `run_once`.

**`show-info.yaml:4` — `hosts: all` подключает `vars/vault.yaml` и дёргает ship-lookup для всех групп.**
Безвредно по факту (delegate_to localhost), но противоречит правилу «даже read-only — с --limit»: запуск без
limit при наличии неживых хостов даёт длинные таймауты. Мелкое уточнение в README не помешает.

### 1.4 LOW

- **Опечатки в именах ключей, ставшие протоколом:** `observer.entryes` (вместо entries, ~везде),
  `ballance` (balance), `probes_queryes`, `directoryes` (в тестах тоже). Единообразно — но новые контрибьюторы
  (и агенты) будут спотыкаться; документировать или переименовать с миграцией.
- **`tools/encrypt-string.sh` — секрет через аргументы** (`echo "$@" | ansible-vault encrypt_string`): попадает
  в `ps`, bash history. *Исправление:* `read -s`/stdin.
- **`tools/decrypt-vault.sh` / `encrypt-vault.sh`** работают только из корня репо (относительный путь
  `vars/vault.yaml`) и не проверяют текущее состояние файла (повторный `decrypt` по зашифрованному — error,
  повторный `encrypt` по открытому — двойная обёртка). Обернуть в `cd "$(dirname "$0")/.."` + проверку
  магической строки.
- **`home_it.code-workspace`, `.vscode/settings.json`** содержат абсолюные пути чужих машин
  (`/mnt/Sheridan/...`) и устаревшие настройки (`python.pythonPath`). Личное — лучше в `.code-workspace`
  вне репо или `*.code-workspace` в gitignore.
- **`deploy-nexus7-devices.yaml:17`** — `templates/nexus7/etc/apt/sources.list.j2` для устройств 2019 года с
  EOL Ubuntu: репозитории почти наверняка мертвы (плейбук не в проде — судя по всему).
- **`group_vars/*` индентированы на 2 пробела под «виртуальным» root** (все файлы начинаются с
  `---` + отступа). Валидный YAML, но сбивает с толку линтеры/редакторы.
- **`README.md`** — 3 строчки + TODO от 2019. Структуру проекта (merged_vars, ship-lookup, теги ролей,
  правило «только --limit») описывает только AGENTS.md — стоит продублировать ссылку в README.
- **`vars/sh.yaml`** подключается вручную из host/group_vars-цепочек, в vars_files плейбуков его нет —
  проверить, что все шаблоны, использующие `sh.colors`, его получают (иначе — неясная ошибка шаблонизации).
- **`test.yaml`, `dump-merged-vars.yaml`, `show-info.yaml`** — рабочие песочники в корне; стоит перенести в
  `tools/` или помечать в README, чтобы не светились как деплой-плейбуки.
- **`inventory.ini:[guests]`, `[without_internet]` firewall-блоки закомментированы** — группа
  `without_internet` сейчас не получает ни одной firewall-переменной; если роль firewall ожидает
  `<group>_to_internet` для каждой группы, изоляция этих устройств держится только на дефолтной policy
  (см. секцию A про роль firewall).

---

## 2. Роли

## Часть C: мониторинг (observer, telegraf, prometheus, grafana, node_exporter, smartctl(+exporter), nftables/mikrotik/bind/mqtt/wmi exporters, journald, logrotate)

Ключевые утверждения проверены вручную (hardcoded API-ключ, `--web.enable-admin-api`, mode 0644 с секретами,
`secret_key` через md5, `arguments` в ping) — подтверждены.

### CRITICAL

- **`roles/grafana/tasks/main.yaml:17` + `roles/grafana/templates/etc/grafana/grafana.ini.j2:40-42`** — `grafana.ini`
  с `admin_user`/`admin_password` и `secret_key` из vault пишется с `mode: 0644`. Любой локальный пользователь gate
  читает пароль админа Grafana, доступного из интернета (`to: both`). → `0640 root:grafana` (или 0600).
- **`roles/mikrotik_exporter/tasks/main.yaml:32` + `templates/etc/mikrotik_exporter.yaml.j2:7-8`** — `/etc/mikrotik_exporter.yaml`
  с логином/паролем `mikrotik_secrets.monitoring_user` **всех** устройств mikrotik — `mode: 0644`. Мировой доступ к
  учётке RouterOS. → `0640`, группа сервис-юзера.
- **`roles/prometheus/templates/etc/prometheus/prometheus.yaml.j2:17`** — API-ключ OctoPrint `80ACA68A…` захардкожен
  в git и рендерится в файл 0644. Прямое нарушение правила «секреты только в vault» (AGENTS.md). → перенести в vault
  и **ротировать ключ**.

### HIGH

- **`roles/grafana/templates/etc/grafana/grafana.ini.j2:42`** — `secret_key = {{ (grafana.login + grafana.password) | md5 }}`:
  детерминированный производный ключ; компрометация пароля = компрометация подписи cookies/remember-me. → отдельный случайный секрет.
- **`roles/mqtt-exporter/tasks/main.yaml:11-15` + `templates/etc/mqtt-exporter.yaml.j2:3-4`** — конфиг с `mqtt_users.exporter.pw`
  вообще без `mode` (наследуется umask). → `mode: 0600`.
- **`roles/observer/tasks/main.yaml:51-56` + `templates/etc/observer/config.yaml.j2:27`** — telegram-токен бота в
  `/etc/observer/config.yaml` с 0644 → угон бота локальным юзером. → 0600.
- **`roles/observer/templates/etc/observer/config.yaml.j2:56`** — `{% for entry in merged_vars.observer.entryes.logfile %}`
  без `| default([])`; ключ `logfile` определён только в `group_vars/gentoo.yaml`, а observer подключён и на не-gentoo
  хостах (`deploy-linux-servers.yaml:25`, cephos-*) → UndefinedError при деплое. `entryes.journald` (строка 43) — того же.
- **`roles/telegraf/templates/etc/telegraf/telegraf.d/ping.conf.j2:2-93`** — у `[[inputs.ping]]` метод по умолчанию `native`,
  в котором опция `arguments` **игнорируется**: `-I <iface>`, `-4/-6`, `-c/-i/-W/-w` не применяются. Вся «статистика по
  интерфейсам» фиктивна (метки interface/network врут). → `method = "ping"` + capabilities (закомментированы в
  `roles/telegraf/tasks/main.yaml:46-47`), либо native-опции (`count`, `timeout`, `ping_interval`).
- **`roles/wmi_exporter/tasks/main.yaml:31-32`** — элементы `arguments` заканчиваются литеральным ` \` (остаток переноса):
  msiexec-свойства `ENABLED_COLLECTORS=… \` битые; коллекторы могут не примениться, а `creates_service` не даст
  переустановить. Убрать `\`.

### MEDIUM

- **`roles/grafana/templates/etc/grafana/grafana.ini.j2:20,26,34,77`** — bool'ы рендерятся как `yes/no`; Grafana ждёт
  `true/false` (`strconv.ParseBool`), иначе молча откат к дефолту. → `| ternary('true','false')`.
- **`roles/grafana/tasks/main.yaml:21-33`** — деплой alerting-шаблона в `/var/lib/grafana/alerting/1/`: каталог не
  создаётся (упадёт на свежей машине); ни `[alerting]` в ini, ни unified alerting на файл не ссылаются — вероятно не используется.
- **`roles/prometheus/tasks/main.yaml:74`** — `--web.enable-admin-api`, Prometheus доступен всей внутренней VLAN через
  nginx (`simple_proxy.conf.j2:41` ещё и срезает `Authorization`) → любой хост LAN может вытереть TSDB. Отключить;
  чистку делать через `::1` (`clean-prometheus-metrics.yaml`).
- **`roles/smartctl/tasks/main.yaml:11-14`** — `shell: update-smart-drivedb` без `changed_when` → всегда changed.
- **`roles/node_exporter/templates/usr/local/bin/textfile-script-runner.j2.sh:3`** — неатомарная запись `.prom`:
  textfile-коллектор может прочитать неполный файл и отбросить **весь** файл. → `*.prom.tmp` + `mv`.
  `roles/smartctl/files/usr/local/bin/smartctl-exporter.sh`: парсинг только под SATA-таблицу, для NVMe даст мусор;
  несогласованные labels `dev`/`device`.
- **`roles/observer/tasks/main.yaml:26-29`** — пользователь `observer` в группе `root`: демону с токенами выдаётся
  чтение «всего, что читает root». Не нужно (journal — `systemd-journal`, portage — `portage`).
- **`roles/observer/defaults/main.yaml:5`** — `observer_positions_file: /tmp/observer.positions`: после reboot парсинг
  логов начинается заново → шквал дублей алертов. → в `{{ storage_folder }}`.
- **`roles/telegraf/defaults/main.yaml:7-10` + `ping.conf.j2:3,19`** — deadline `-w` 15s при default `timeout="5s"`
  плагина (медленные ответы теряются); `urls = groups.all` — пинг ~всех 104 инвентарных хостов (телефоны/камеры) каждые 15 c.
- **`roles/mqtt-exporter/tasks/main.yaml:48`** — `on_changed: reloaded` при SIGTERM: экспортёр не перечитывает конфиг —
  смена пароля не применится. → `restarted`.
- **`roles/grafana/templates/etc/grafana/qwe`** — мёртвый дубликат `grafana.ini.j2` (коммит `3ba4c1d`), ссылок нет,
  содержит те же обращения к секретам и захардкоженный `root_url=…:19`. Удалить — ловушка.
- **`roles/prometheus/templates/etc/prometheus/prometheus.yaml.j2:26-27`** — `rule_files: /etc/prometheus/rules/*.conf`,
  но правила никто не кладёт → алертов нет, при этом observer слушает вебхуки (`host_vars/gate/observer.yaml:4-7`).
- **`roles/mikrotik_exporter/tasks/main.yaml:59` vs `:76-77`** — сервис слушает только `[::1]:9436`, а `connect_exporter`
  для не-gate регистрирует таргет `<host>:9436` → скрейп битый при деплое вне gate (у nftables/smartctl bind согласован).
- **`roles/logrotate/…`** — на Debian/Ubuntu пакетный `/etc/cron.daily/logrotate` + собственный systemd-timer = двойная
  ротация; пакетные `/etc/logrotate.d/{wtmp,btmp}` перезаписываются. На Gentoo безопасно (cron выключен).
- **`roles/smartctl_exporter`** — portage-only (`install_ebuild`), но подключён на всю `workstations_linux`, включая
  не-gentoo `spc-qemu-br`, `dlb` → упадёт. Нужен gating по дистрибутиву (как у telegraf/node_exporter).

### LOW

- `roles/prometheus/handlers/main.yaml:2-11` — двойной рестарт prometheus на gate (оба обработчика).
- `roles/prometheus/tasks/main.yaml:70` — deprecated `--storage.tsdb.retention` → `…retention.time`.
- `roles/node_exporter/tasks/main.yaml:8-10` — мёртвые set_fact, противоречащие `dist_difference`;
  `handlers/main.yaml:2-5` — нотификатор не вызывается (рестарт через `systemd_unit.on_changed`).
- `roles/telegraf` — мёртвые шаблоны `docker/hddtemp/snmp.conf.j2` (community `public`), `exec.conf.j2:3` с
  `commands = [""]`, неиспользуемый `deploy_smart_plugin.yaml`; copy-paste имена задач «nginx sub_status» в
  `deploy_ping_plugin.yaml:2`, `deploy_nvidia_smi_status_plugin.yaml:9`.
- `roles/telegraf/tasks/{Debian,Ubuntu}/packages.yaml:3` — deprecated `apt_key` (удалён в новых ansible-core).
- `roles/smartctl` — роль целиком не вызывается (используется только `smartctl_exporter`) — кандидат на удаление.
- `roles/bind_exporter/tasks/main.yaml:19` — захардкоженный таргет `[::1]` вместо `bind_exporter.listen.addr`.
- `roles/wmi_exporter/tasks/main.yaml:11` — старый MSI v0.5.0 (проект переехал на grafana/wmi-exporter), нет handler'а рестарта.
- `roles/grafana/templates/…grafana.ini.j2:3`, `roles/observer/templates/…config.yaml.j2:3-5` — неиспользуемые
  `{% set %}`/комментарии с обращениями к чужим секретам.
- `roles/observer/tasks/main.yaml:69-76` — python-шаблоны `.tpl` деплоятся модулем `template:`; будущий `{%` внутри
  исполнится на стороне ansible → надёжнее `copy:`.
- `roles/grafana/templates/…grafana.ini.j2:19` — `root_url http://` при внешнем TLS 443 → битые редиректы наружу.

### Резюме по ролям (мониторинг)

| Роль | Оценка | Главное |
|---|---|---|
| observer | работает | токен 0644, `logfile` без default ломает не-gentoo, юзер в группе root |
| telegraf | работает, метрики врут | ping `arguments` не работают (native), мёртвые шаблоны, apt_key |
| prometheus | работает | ключ OctoPrint в git, admin API в LAN, пустые rule_files |
| grafana | работает | пароль+secret_key 0644, md5 secret_key, yes/no bool, файл-ловушка `qwe` |
| node_exporter | аккуратно | неатомарная запись .prom |
| smartctl | мёртвая роль | удалить/реанимировать |
| smartctl_exporter | ок | нет gating по дистрибутиву |
| nftables_exporter | чисто | — |
| mikrotik_exporter | ок на gate | пароли 0644; bind-рассинхрон вне gate |
| bind_exporter | компактно | хардкод `[::1]` |
| mqtt-exporter | ок | конфиг без mode, reload без поддержки |
| wmi_exporter | хрупко | битые `\` в аргументах MSI |
| journald | ок | — |
| logrotate | ок на Gentoo | двойная ротация на apt-дистрах |

---

## Часть F: IoT/медиа (mosquitto, zigbee2mqtt, yandex2mqtt, neolink, onvif_srvd, v4l2rtspserver, videostreamer, video_processing, openwebrx, gps, gai, klipper, octoprint)

Ключевые утверждения проверены вручную (plaintext-пароли mosquitto без mode, креды в `tasks/videostreamer`,
`zigbee2mqtt_pan: 256` → байты >255, скрипты с секретами 0755) — подтверждены.

### CRITICAL

- **`roles/mosquitto/tasks/main.yaml:24-37` + `templates/etc/mosquitto/auth.txt.j2:2`** — `/etc/mosquitto/auth.txt`
  рендерится **открытыми plaintext-паролями** (`{{ mqtt_users[key].pw }}`), `mode` не задан (→0644), без `no_log`/`diff: false`;
  при `[diff] always=yes` пароли печатаются в вывод. Далее `mosquitto_passwd -U` (строка 36) хеширует файл на месте, а
  следующий прогон template снова видит «desired=plaintext ≠ current=hash» → **каждый деплой перезаписывает хеши
  plaintext'ом и перезапускает брокер** (notify строка 32). → рендерить хешы (`password_hash('sha512_crypt')`/pre-hash),
  `mode: 0600`, `no_log: true`, `diff: false`.
- **`roles/yandex2mqtt/tasks/main.yaml:50-58` + `templates/opt/yandex2mqtt/config.js.j2:6-7,32-33,42-44`** — oauth-токен
  Яндекса, `clientSecret`, пароль пользователя в `/opt/yandex2mqtt/config.js` с **закомментированным `mode`** (строка 58)
  → 0644; секреты светятся в diff. → `mode: 0600`, `no_log: true`, `diff: false`.
- **`roles/video_processing/tasks/main.yaml:23-38` + `templates/usr/local/bin/ip-camera-view*.sh.j2:35,45 / 12`** —
  RTSP-креды камер/DVR из vault вшиваются в скрипты `/usr/local/bin` с `mode: 0755` на всех Linux-workstation.
  → креды в конфиг 0600/netrc, не в world-readable скрипт.
- **`roles/video_processing/templates/usr/local/bin/ip-camera-view-wall.sh.j2:6-8` + `ip-camera-view.sh.j2:4`** —
  шаблоны **падают с KeyError**: `cameras_secrets` в vault содержит только 6 ключей, а генерация идёт по всем камерам со
  `stream_paths` — для `ip-camera-cube` секрета нет; в wall-шаблоне `cameras_secrets[...]` вычисляется **до** проверки
  `stream_paths` → падение `video_processing` на воркстанциях для `ip-camera-gate/-garage/smart-camera-one`.
  Плюс wall-скрипт жёстко ожидает ровно 3 входа (`[0:v][1:v][2:v]`, `amerge=inputs=3`), камер со стримами сейчас 6.

### HIGH

- **`roles/videostreamer/tasks/main.yaml:46-48`** — креды `admin:admin@10.0.0.42`, `viewer:viewer@10.0.0.172`
  **закоммичены в tasks открытым текстом** и попадают в unit-файлы 0644. → в vault.
- **`roles/v4l2rtspserver/tasks/camera.yaml:20`** — `-U login:{{ pw }}` в `ExecStart`: пароль камеры в
  `/etc/systemd/system/v4l2-rtsp-daemon-*.service` (0644) и в `ps`. → `EnvironmentFile` 0600. Плюс
  `handlers/main.yaml:1` пуст (`---`), а `tasks/Ubuntu/packages.yaml:45` notify-ит несуществующий
  `restart v4l2-rtsp-daemon` → ошибка handler'а.
- **`roles/onvif_srvd/tasks/Ubuntu/packages.yaml:41-42` + `handlers/main.yaml:2`** — handler рестартует юнит `onvif-daemon`,
  которого нет: реальные имена `onvif-daemon-{{ i_camera.name }}` (`tasks/main.yaml:24`). Нужен loop по камерам.
- **`roles/zigbee2mqtt/templates/opt/zigbee2mqtt/data/configuration.yaml.j2:30-55`** — `zigbee2mqtt_pan: 256`
  (`defaults/main.yaml:10`) → `ext_pan_id` = 257…271, `network_key` = 273…303: **все значения >255, невалидны как байты**;
  плюс сетевой ключ детерминирован из публичного `pan_id` из git — любой читатель репо может вычислить Zigbee-ключ сети.
  → случайные ключи в vault. Строки 14-15: пароль MQTT без кавычек (спецсимволы сломают YAML); файл 0644 → `mode: 0600`.
- **`roles/klipper/tasks/main.yaml:53-57`** (роль закомментирована в deploy-3dprint, но «на полке»): `ExecStart` ссылается
  на `{{ virtualenv.path }}/klipper.cfg`, который роль нигде не создаёт; юзер klipper без `dialout` (нет доступа к
  serial/USB); `tasks/Ubuntu/packages.yaml:17` — пакета `python-dev` в актуальных Ubuntu нет (`python3-dev`);
  репо `KevinOConnor/klipper` переехало в `Klipper3d/klipper`.

### MEDIUM

- **`roles/neolink/templates/etc/neolink.toml.j2:1-9,19-20`** — условие `hostvars[camera].neolink` никогда не истинно
  (переменная не определена ни для одного хоста) → конфиг всегда только с зашитыми `admin/admin` (файл 0644), камеры не
  проксируются; при выставляемом флаге `selectattr('name','match','Internal')|first` упадёт на камерах с интерфейсами
  «WiFi/Ethernet»; `password = ""` для камер — подключение без авторизации.
- **`roles/videostreamer/tasks/Ubuntu/packages.yaml:12`** — каталог создаётся по `v4l2rtspserver_build_path` вместо
  `videostreamer_build_path` (копия из соседней роли); в `apt` нет `golang`, но блок 22-25 делает `go build`;
  `copy` бинарника без notify.
- **`roles/onvif_srvd/defaults/main.yaml:9-10,17-18`** — креды `admin:admin` и IP/порты зашиты в defaults (в git),
  хотя реальные креды есть в vault.
- **`roles/gps/tasks/main.yaml:19-27`** — роль на gate (Gentoo), но конфиг пишется по Debian-пути `/etc/default/gpsd`
  (Gentoo-инициалка читает `/etc/conf.d/gpsd`); `gpsd.j2:2` `START_DAEMON="false"` запрещает демон; роль только
  `enabled: yes` без `state: started`; udev-правила (11-17) без handler `udevadm control --reload`.
- **`roles/yandex2mqtt`** — `config.js.j2:22-24` путь certbot и `port: 8443` зашиты, `yandex2mqtt_web_port` (defaults:6)
  только в nginx → рассинхрон при смене порта/домена; `tasks/main.yaml:69` домен `sheridan-home.local` хардкодом.
- **Идемпотентность сборок:** `roles/yandex2mqtt/tasks/main.yaml:41` (`npm install`) и
  `roles/zigbee2mqtt/tasks/main.yaml:53-62` (`npm run build`) без `changed_when` — всегда changed.
  `zigbee2mqtt/tasks/main.yaml:33` — **`version: dev`** в проде (git `force: yes` без пина); yandex2mqtt — форк
  `lasthead0/yandex2mqtt` вообще без `version`.
- **`roles/octoprint/tasks/main.yaml:33-55`** — `on_changed: restarted` + `state: started`: изменённый unit перезапускает
  OctoPrint **посреди активного печати**. Для octoprint/klipper/zigbee2mqtt — `on_changed: noop` + ручной перезапуск.
- **`roles/mosquitto/tasks/main.yaml:2-7`** — deprecated `apt_key` + ключ по **http** (MITM на ключ apt-репозитория).
  → `deb` + `signed-by` armored key, https.
- **`roles/system_user/tasks/setup_user.yaml:16-17`** — сервисным юзерам ставится `sha512(md5(name + "babylon5"))` —
  предсказуемый хеш по имени (salt — константа из vault). Смягчено `shell: /bin/false`, но лучше `password_lock: yes`.

### LOW

- `roles/zigbee2mqtt/tasks/main.yaml:71` — `with_items`; циклы по include: `onvif_srvd/tasks/main.yaml:19`,
  `v4l2rtspserver/tasks/main.yaml:20`, `video_processing/tasks/main.yaml:3-12` — ansible 2.19 не рекомендует.
- `roles/gai/tasks/main.yaml:4`, `video_processing/tasks/main.yaml:16,35` — `src: "templates/..."` с двойным префиксом
  (работает только за счёт fallback-поиска от корня роли).
- `roles/openwebrx/` — только README, никто не вызывает; мёртвая роль.
- `roles/klipper/handlers/main.yaml:2` — handler называется `restart neolink` (копипаст), юнит в нём klipper.
- `roles/zigbee2mqtt/templates/...configuration.yaml.j2:56-61` — friendly_name устройств зашиты в шаблон роли;
  `deploy-iot.yaml`: `zigbee2mqtt` (state: started) идёт **до** `mosquitto` — при первой установке z2m стартует без брокера.
- `roles/mosquitto/templates/etc/mosquitto/conf.d/main.conf.j2` — сам конфиг хорош (`allow_anonymous false`,
  listener 127.0.0.1 + `internal_*`, без 0.0.0.0), но завязан на то, что пакетный `mosquitto.conf` включает
  `include_dir /etc/mosquitto/conf.d` — зафиксировать явно.

### Резюме по ролям (IoT/медиа)

| Роль | Оценка | Главное |
|---|---|---|
| mosquitto | auth ок, учётки — нет | plaintext в 0644 + перезахешивание каждый прогон |
| zigbee2mqtt | работает, но хрупко | dev-ветка, невалидные/публичные Zigbee-ключи, конфиг 0644 |
| yandex2mqtt | работает | oauth+secret+пароль без прав и no_log |
| neolink | no-op | флаг не определён, admin/admin зашит |
| onvif_srvd | сборка ок | notify в несуществующий юнит |
| v4l2rtspserver | работает | креды в ExecStart, пустой handler |
| videostreamer | не собирается | неверная переменная пути, нет golang, креды в git |
| video_processing | падает на части камер | KeyError в шаблонах, секреты в 0755 |
| openwebrx | заглушка | удалить/реализовать |
| gps | не работает как задумано | Debian-путь на Gentoo, демон выключен, нет udev-reload |
| gai | чисто | мелочь по `src:` |
| klipper | сырая (отключена) | нет printer.cfg, нет dialout |
| octoprint | корректна | рестарт посреди печати; хост вне inventory |

---

## Часть D: сеть (3proxy, nginx, letsencrypt, pppoe, tor, dhcp, dyn_dns, bind, resolved, ntp, ntpd, sshd, network_interfaces, fail2ban)

Проверено вручную: `allow *` в 3proxy, отсутствие роли fail2ban в плейбуках, hardcode `cephos.live`,
pppoe secrets 0644, отсутствие `validate` в sshd — подтверждены. Утверждение агента о «неактивном merged_vars»
**опровергнуто эмпирически** (см. MEDIUM-1 ниже).

### CRITICAL

- **`roles/3proxy/templates/etc/3proxy.cfg.j2:10-14,23-27`** — после `auth strong` и `users …` стоит **`allow *`**:
  в 3proxy это разрешает соединения всем, включая неаутентифицированных — заявленная парольная авторизация не работает.
  При этом `proxy`/`socks` биндятся на **публичный IP** `external_kis_0` (строки 16-21, 29-34) → открытый анонимный
  HTTP-прокси и SOCKS на WAN с апстримом в tor. Проверено вручную. → `allow login1,login2,…` из `users`.
- **`roles/3proxy/templates/etc/3proxy.cfg.j2:11-13,24-26` + `roles/3proxy/tasks/main.yaml:29-37`** — пароли
  (`proxy3_secrets`) в `/etc/3proxy.cfg` plaintext с `mode: 0644`; блок `users`/`allow` продублирован дважды;
  при `[diff] always=yes` пароли печатаются в вывод деплоя. → 0600, убрать дубль, подавить diff.

### HIGH

- **`roles/pppoe/tasks/main.yaml:17,30,43`** — `/etc/ppp/{pap,chap}-secrets` с `mode: 0644` (проверено) → 0600.
- **`roles/tor/tasks/main.yaml:24-30`** — `shell: tor --hash-password {{ control_password }}` без `no_log`: пароль в
  `cmd` результата и в логах; неквотированная интерполяция в shell (спецсимволы парола ломают/инжектят команду).
- **`roles/bind/templates/etc/bind/named.conf.j2:5` + порядок в `deploy-gate.yaml:27-28`** — `named.conf` безусловно
  включает `/etc/bind/dyn_dns.key`, а TSIG-ключ создаёт роль `dyn_dns`, идущая **после** `bind` → на чистом хосте
  named не стартует (bootstrap DNS сломан). → ключ до bind, или условный include.
- **`roles/bind/templates/etc/bind/named.conf.j2:136`** — hardcode `include "…/cephos.live.zones.include"` при
  отсутствии зоны `cephos.live` где-либо в репозитории (файл живёт только руками на gate) → отсутствие файла =
  named не стартует вообще, падает весь DNS. Проверено. → завести зону в `bind.zones` или гарантированно деплоить include.
- **`roles/nginx/tasks/main.yaml:29-41` + `simple_filesharing.conf.j2:30-35`** — файловая шарашка `/var/www/files`
  (`autoindex on`, `client_max_body_size 1024g`) **без аутентификации** на публичном `files.sheridan-home.ru`;
  на хостах без `external_*` (cephos-серверы) vhost рендерится **без `listen`** → nginx включает его как
  default на `*:80` — листинг файлов по HTTP на всех интерфейсах. → gate-only + auth_basic + guard пустого listen.
- **`roles/fail2ban/tasks/main.yaml` (вся роль)** — роль ставит только пакет: 4 готовых шаблона (jail/filter/action)
  никем не деплоятся, сервис не включается, и сама роль **не подключена ни в одном плейбуке** (проверено).
  При этом sshd слушает публичные адреса. Brute-force-защиты SSH нет.
- **`roles/letsencrypt/tasks/main.yaml:1-10`** — роль-заглушка: только установка certbot; ни выпуска, ни renew-таймера,
  ни deploy-hook, и роль не вызвана из плейбуков. Весь TLS nginx зависит от файлов, которые ansible не создаёт/не
  обновляет → сертификат протухнет (90 дней), на чистом хосте nginx не стартует (`nginx -t` в ExecStartPre).
- **`roles/sshd/tasks/main.yaml:7-15`** — `sshd_config` без `validate: sshd -t -f %s`, handler рестартует
  `ssh-daemon` на всех хостах сразу (forks=16) → опечатка в конфиге = потенциальный одновременный SSH-lockout
  всей инфраструктуры. Проверено (validate нет).
- **`roles/nginx/templates/etc/nginx/sites/simple_proxy.conf.j2:47-86`** — внешний (443) vhost не поддерживает
  `auth_basic`: любой target `to: external/both` публикуется в интернет без аутентификации прокси (grafana — `to: both`);
  внутренний vhost наоборот всегда режет `Authorization` (строка 41) — ломает basic-auth приложения в LAN.
  По образцу `ai.conf.j2:35-36` добавить опциональный auth в external-блок.
- **`roles/pppoe/handlers/main.yaml:6-15`** — notify `"restart pppoe@{{ provider }}"` матчится только на захардкоженный
  handler `restart pppoe@rt`; для второго провайдера уведомление молча теряется (конфиг применён, сервис не перезапущен).
  Обобщённый handler с loop не notified никем.
- **`roles/dhcp/templates/etc/dhcp/dhcpd4.conf.j2:20-21` + `dhcpd@.service.j2:7-8`** — опции 6/42 заданы **именами**
  (`ns.<domain>`, `ntp.<domain>`): dhcpd резолвит их при парсинге, `ExecStartPre=dhcpd -t` выполняется при каждом
  старте, а unit не имеет `After=named` → гонка при загрузке роняет `dhcpd@4` — сеть без DHCP. → IP-литералы или `After=`.

### MEDIUM

- **`vars_plugins/merged_vars.py` — доступен в плейбуках, но НЕ в ad-hoc-режиме.** Агент-ревьюер предположил, что
  плагин не активирован (`VARIABLE_PLUGINS_ENABLED default=['host_group_vars']`). Проверено эмпирически: в рантайме
  **плейбука** `merged_vars is defined → True` (adjacent-каталог `vars_plugins/` подхватывается), а в ad-hoc
  (`ansible localhost -m debug`) — undefined. Для отладки это ловушка («merged_vars сломан!» — нет). Рекомендация:
  зафиксировать `vars_plugins_enabled = host_group_vars,merged_vars` в `ansible.cfg` явной строкой — текущее
  поведение держится на auto-enable и может измениться с версией core.
- **`roles/network_interfaces/tasks/main.yaml:9-17` + handlers** — udev-правила NIC меняются, но `udevadm control
  --reload-rules` не вызывается (только рестарт networkd) → переименование только после reboot.
  `templates/usr/local/bin/interface-up.sh:3` — битый Jinja (`{% for line in  %}`), файл никем не деплоится.
- **`roles/nginx/tasks/main.yaml:29-37`** — `owner/group: nginx` захардкожены (рядом используется
  `dist_difference.nginx.user`): на Debian/Ubuntu (pi-camera-3dp/Raspbian) пользователя `nginx` нет → задача падает;
  `include_tasks "{{ ansible_distribution }}/packages.yaml"` не знает Raspbian/Armbian.
- **`roles/nginx/templates/etc/nginx/nginx.conf.j2:34`** — `ssl_protocols TLSv1.2 TLSv1.1 TLSv1` → убрать TLS1.0/1.1.
- **`roles/nginx/templates/etc/nginx/sites/simple_proxy.conf.j2:37,79`** — жёсткий `Connection "upgrade"` на всех
  запросах вместо уже определённого `$connection_upgrade` (строки 7-11, в `ai.conf.j2:44` — правильно) → ломаются
  keepalive/обычные клиенты; `map` дублируется в каждом sites-файле.
- **`roles/nginx/templates/etc/nginx/sites/simple_site.conf.j2:9-10`** — только :80 без TLS; `selectattr(...)|first`
  без guard на хостах без `external_kis/he` → ошибка шаблона.
- **`roles/nginx/tasks/simple_site.yaml:12-20`** — `htpasswd` без `no_log` (в main.yaml для `ai` есть); auth-файл
  деплоится **после** vhost → первый reload с отсутствующим `auth_basic_user_file`.
- **`roles/dyn_dns/tasks/main.yaml:18-32`** — результат `tsig-keygen` (секрет) регистрируется без `no_log`.
- **`roles/dhcp/templates/etc/dhcp/dhcpd4.conf.j2:47-48`** — `hostvars[h].network` без `default([])` и `'ipv4' in …ip`
  без проверки определения (в dhcpd6 такие guard'ы есть): один хост без `network`/`ip` (камеры, IoT, windows) валит
  рендер всего dhcpd4.
- **`roles/ntpd` vs `roles/ntp`** — путаница-пара: `ntpd` выключает `systemd-timesyncd`, а handler роли `ntp` его
  `restarted` (воскрешает). Пересечение `resolved` (link) vs `bind` (file) за `/etc/resolv.conf` — мина при
  пересечении групп.
- **`roles/tor/templates/etc/tor/torrc.j2:105`** — `warn.log` пишется, но logrotate роли настроен только на
  notices/debug → бесконечный рост.
- **`roles/bind/templates/etc/bind/named.conf.j2:35-42`** — listen вырезает `type == pppoe`, но в зоне публикуется
  A-запись `ns` на `rt_ip` (defaults:58-59,86-87) → вторичный NS не отвечает. Там же `interface.ip[ip_ver]` без
  проверки строки `'dynamic'`.
- **`roles/sshd/templates/etc/ssh/sshd_config.j2:48`** — sftp-подсистем с Gentoo-путём `/usr/lib64/...` → sftp сломан
  на Debian/Ubuntu-хостах плейбуков.

### LOW

- `sshd_config.j2:4` — `Protocol 2` (удалён из OpenSSH 7.6+) — шум.
- `roles/3proxy/tasks/main.yaml:26`, `roles/nginx/tasks/main.yaml:12` — `with_items`.
- `roles/nginx/tasks/main.yaml:19` — имя задачи с лишней кавычкой; `tasks/simple_filesharing.yaml` — пустой файл.
- `roles/nginx/tasks/simple_proxy.yaml:35` — `{{ nginx.pid_file }}` без `merged_vars.` (два источника истины).
- `roles/bind/templates/etc/bind/pri/arpa.local.zone.j2` — пустой; PTR-зон нет вообще (TODO в
  `domain.local.zones.include.j2:17-25`) — обратимая резолвка не работает.
- `roles/bind/tasks/main.yaml:10-11,36-37` — закомментированный notify; loop из 1 элемента.
- `roles/dhcp/templates/etc/dhcp/dhcpd6.conf.j2:21` — v4-опция `domain-name-servers` в dhcpd6 — мёртвая строка.
- `…dhcpd@/radvd.service.j2:10-11` — `ExecReload` с `;` (systemd не запускает shell) — reload radvd сломан.
- `roles/dhcp/tasks/main.yaml:27-37` — touch leases через `copy` с фиксированным owner — idle-churn прав.
- `roles/tor/tasks/main.yaml:60-65` — notify restart при каждом «включении» enabled-задачей.
- `roles/fail2ban/handlers/main.yaml:1-9` — обработчики рестарта камер (копипаст из чужой роли), к fail2ban отношения не имеют.
- `roles/fail2ban/templates/etc/fail2ban/jail.d/sshd.conf.j2:12` — `maxretry=1` при `findtime=1d`: одна опечатка — бан
  на неделю; ignoreip без VPN/tor-подсетей администратора.
- `roles/ntpd/templates/etc/ntpd/ntpd.conf.j2:19-27,46` — GPS/PPS refclock'и безусловно (без связи с ролью gps);
  `logconfig +all`.
- `roles/dyn_dns/templates/usr/local/bin/dyn_dns.py.j2:192-200` — `nft_add` только добавляет элементы, никогда не
  удаляет; ошибки nft проглатываются.
- `roles/resolved/templates/etc/systemd/resolved.conf.j2:18-19` — LLMNR/MulticastDNS=yes (spoofing-поверхность) —
  задокументировать намерение.

### Резюме по ролям (сеть)

| Роль | Оценка | Главное |
|---|---|---|
| 3proxy | дыра | `auth strong`+`allow *` = анонимный прокси на WAN; секреты 0644 |
| nginx | каркас ок | open fileshare, нет auth на external, TLS1.0, Debian-поломка |
| letsencrypt | заглушка | нет выпуска/renew, роль не вызывается |
| pppoe | работает | секреты 0644; notify только для `rt` |
| tor | аккуратно | control_password без no_log; warn.log без ротации |
| dhcp | работает | гонка dhcpd↔bind; отсутствие guard'ов dhcpd4 |
| dyn_dns | продуман | TSIG-ключ в логах; bootstrap после bind |
| bind | рискованный узел | unmanaged-include cephos.live; нет PTR; не слушает rt_ip |
| resolved | ок | конфликт за resolv.conf с bind |
| ntp/ntpd | ок поодиночке | взаимогашение timesyncd; Windows-часть на chujrh-переменных |
| sshd | базово ок | нет validate → lockout-риск; Gentoo sftp-путь |
| network_interfaces | ок | нет udev-reload; битый неиспользуемый шаблон |
| fail2ban | не существует в деплое | только пакет; шаблоны готовы — внедрить |

---

## Часть B: рабочие станции (awesome, xorg, hyprland, wayland, kitty, flameshot, pipewire, pulseaudio)

⚠️ **Freshness:** роль hy3/hyprland активно переписывалась владельцем прямо во время ревью. Отчёт агента сделан по
снапшоту ~00:50; на момент верификации (~01:30) часть пунктов **уже устранена**. Подтверждённые current-факты
помечены `[подтв.]`, снятые — `[снято]` (проверено против рабочего дерева на дату ревью).

### CRITICAL — все сняты правками владельца во время ревью

- `[снято]` **`roles/hyprland/tasks/packages.yaml:5` — `state: latest` для `gui-hypr/hy3` с notify restart** — файла
  больше нет в дереве; hy3, по комментарию в новом `check.yaml`, ставится через `tasks/main.yaml` (portage).
  Рекомендация остаётся в силе для нового кода: пинить версию (портжош-атом с категорией = «точно установлен, ждём рестарта»,
  без категории = «требуется, пользователь поставит сам» — паттерн `xorg/defaults/main.yaml:17-22`), restart Hyprland
  не слалом kill, а `loginctl terminate-user`.
- `[снято]` **`roles/hyprland/tasks/check.yaml:1-2` — `import_tasks ../../portage/tasks/packages.yaml` без
  `become: true` в main.yaml** — новый `check.yaml` — самостоятельный read-only чеклист (command -v / stat / assert),
  portage из check убран; ссылки на отсутствующие `check.yaml`/`monitors_facts.yaml` в main.yaml — на момент
  верификации каждая задача main.yaml имела `when: ansible_distribution == 'Gentoo'` и файлы присутствуют.

### HIGH

- `[подтв.]` **`roles/xorg/tasks/` — есть только `main.yaml`, `user_part.yaml`; нет `Ubuntu/packages.yaml`,
  `Debian/packages.yaml`** (в defaults `dist_difference.xorg.packages` для них описаны). `deploy-linux-workstations.yaml:37`
  включает xorg всем `workstations_linux` кроме wayland-машины → на не-Gentoo (`dlb`, при включении `spc-qemu-br`)
  `include_tasks "{{ ansible_distribution }}/packages.yaml"` = ошибка. Также `user_part.yaml:2` `~{{ item }}/x11/...`
  разворачивается от **root**-home (`/root/…japan_touchpad.xcu`), а конфиг нужен пользователю.
- `[уточнено]` **`roles/awesome/defaults/main.yaml` — нет верхнеуровневого ключа `awesome`** `[подтв.]` (14 строк, ключей
  `awesome:` нет) — для awesome-специфичных переменных нет namespace. При этом `check.yaml` у роли awesome **нет**
  `[подтв.]`, так что краша `merged_vars['awesome']` сейчас нет — риск только при добавлении check.yaml по образцу
  wayland-ролей. Мелкие несоответствия defaults/шаблонов (powerline `mem`/`load` vs `memgraph`/`loadgraph`,
  `gettaskbybutton` не в awesome-4, `gap_size` не существует) — `[не проверялось досконально]`, править по факту.

### MEDIUM

- `[снято]` **`roles/pipewire/tasks/check.yaml` — заглушка с `when: false`** — новый check.yaml содержит полный
  чеклист (binaries/paths/assert), `when: false` и «ТРЕБУЕТСЯ ДОБАВИТЬ» в нём нет.
- `[уточнено]` ключ монитора в dunst: новый механизм — `*.dunst.monitor` ∈ `wayland.monitors`, проверяется assert'ом в
  `hyprland/tasks/check.yaml` `[подтв.]` — опечатка ключа больше не «съедается» шаблоном, а ловится до деплоя.
  Остаточный риск: `wayland.monitors` определён только в `host_vars/spc/wayland.yaml` (в defaults wayland его нет) —
  для второй wayland-машины нужно не забыть завести.
- `[уточнено]` **согласованность id воркспейсов** — `hyprland.workspaces`/`app_workspaces` теперь в
  `roles/hyprland/defaults/main.yaml:29,38` `[подтв.]`, и `check.yaml` проверяет unknown-workspace assert'ом
  (без него `workspace = 4` и `workspace = 4, monitor` молча плодили два разных воркспейса). Паттерн стоит
  документировать как обязательный для всех, кто правит hy3-конфиги.
- `[не проверялось]` раздувание merged_vars: `merged_vars['hyprland']` тянет ~600 строк конфига на каждый хост
  группы/машины — архитектурная особенность проекта (см. глобальный слой), лечится `omit`-фильтром в плагине.

### LOW

- `[не проверялось досконально]` неатомарное раскрытие пользовательских конфигов (~/.config/kitty, awesome, hypr —
  частичное применение при разрыве сессии; паттерн `ly/tasks/main.yaml:11-16` с staging tmp+mv — эталонный);
- `{% if %}`-обёртки внутри `ini_section` в `flameshot/templates/home/flameshot/settings.ini.j2` (мусор в diff);
- `hyprland/templates/home/hypr/environment.lua.j2:5` — комментарий «в переменных окружения» в теле `env`-блока;
- дублирование темы между `wayland/defaults/themes/github-dark.yaml` и `hyprland/defaults/themes/github-dark.yaml`
  (dtl vs dtp откалиброваны под каждый рендерер — при правке цвета менять оба);
- `~/.config/hypr/layout.lua` без `.j2` — при переезде на hypr-org потеряется при `find -name '*.j2'`;
- `layout.hy3.lua.j2:105` — закомментированный `bind SUPER_SHIFT,Q,exec,logout.sh` — реальный logout только через ly.

### Резюме по ролям (рабочие станции)

| Роль | Оценка | Главное |
|---|---|---|
| hyprland | перерабатывается прямо сейчас | критика снапшота снята; остаются идемпотентность рестартов и контроль версий hy3 |
| wayland | согласован с hyprland | monitors только в host_vars/spc; theme-дубль |
| xorg | Gentoo-only на деле | нет Ubuntu/Debian packages; user_part пишет в root-home |
| awesome | рабочая, defaults рассинхронизированы | нет ключа `awesome`, несоответствия модулей/опций шаблонам |
| kitty / flameshot / ly | чисто (выборочно проверено) | — |
| pipewire | чеклист восстановлен владельцем | ключ монитора теперь ловится assert'ом |
| pulseaudio | Gentoo-only (консольный вход) | задокументировать ограничение |

---

## Часть A: firewall (крупнейшая роль, ~1 МБ)

Проверено вручную: `network_services` подключён только в `deploy-gate.yaml`/`deploy-gameservers.yaml`; в
`host_vars/cephos-*` ноль вхождений `ifname`; анти-спуф `100.64.0.0/10` без `ct state new`; `th` без `dport` при
отсутствии `ports`; `external_interface.ip.ipv6` без guard — всё подтверждено.

### CRITICAL

- **`roles/firewall/tasks/main.yaml:74-85` + `templates/etc/nftables/services.set.j2:4`** — `network_services`
  определяется только в `vars/network_services.yaml`, который в `vars_files` лишь у `deploy-gate.yaml:10` и
  `deploy-gameservers.yaml:10`. Роль подключена также к `servers_linux` (`deploy-linux-servers.yaml:20`) → там
  `network_services.items()` падает на Undefined, роль не дорабатывает даже до `import_role: systemd_unit` —
  **на cephos-серверах firewall не устанавливается вообще**. → перенести в `group_vars/all/` или defaults роли,
  зависимости оформить через `meta/main.yaml`.
- **Вся роль на 100% привязана к gate, но подключена и другим группам.** `nftables.rules.j2:7-11`: у хостов, где
  элементы `network` без `ifname` (все `host_vars/cephos-*` — проверено, probe-*), `selectattr('ifname',…)` даёт
  `[]` → `| first` Undefined → падение lookup `nft` (`lookup_plugins/nft.py:32`). Важно: «наивная починка»
  (default-значения) хуже текущей поломки — `chain input policy drop` (`nftables.rules.j2:239`) с пустым `to_self`
  (`to_host` определён только у gate) = полная блокировка SSH на этих серверах. → ограничить область роли gate'ом
  (явный флаг/`when`) либо вынести gate-специфичные блоки (tor, guests, slaac, mangle) в include-фрагменты и
  задать `ifname` всем.
- **`roles/firewall/templates/etc/nftables/nftables.rules.j2:257`** — анти-спуф-набор для `iif <external>` включает
  `100.64.0.0/10` и применяется ко всем внешним интерфейсам, включая `external_rt_0`, у которого PPPoE-гейтвей
  `100.105.0.1` лежит **внутри CGNAT-диапазона** (`vars/network.yaml:44`). Правило без `ct state new` (в отличие от
  соседних) роняет в forward и established-возврат провайдера. → исключить префикс/адрес провайдера, добавить `ct state new`.

### HIGH

- **`nftables.rules.j2:213-218`** — в `to_self` при правиле `to_host` **без ключа `ports`** рендерится
  `… meta l4proto {tcp, udp} th limit rate …` — `th` без поля, синтаксическая ошибка nft, `nft --check` отвергает
  весь ruleset. Сейчас латентно (все правила gate порты задают) — сработает при первом же новом правиле. → `{% if %}` на всё `th …`.
- **`tasks/main.yaml:109-114` + `lookup_plugins/nft.py:32`** — юнит только `after: network-online.target` без
  `wants` (порядок не гарантирован); `as_if()` для static/virtual генерирует `iif <имя>` (по ifindex) — интерфейса
  нет при загрузке → `nft -f` падает; `type: oneshot` + `Restart=no` → после сбоя система **остаётся полностью
  открытой** (fail-open) без повторов. → `wants`, переход на `iifname/oifname`, fail-closed проверка после старта.
- **`templates/usr/local/bin/firewall-manager.sh.j2:35-40`** — `reload()` = `flush ruleset` → затем загрузка:
  на каждый reload открывается полностью нефильтрующее состояние между командами; `nft -f` сам атомарен
  (файл начинается с `flush ruleset`). → просто `load`. Неизвестная команда в `case` выходит с кодом 0 — systemd
  считает любой вызов успешным.
- **`group_vars/all/all.yaml:3-6`** — `firewall.all_to_internet.services: [web]` для группы `all` создаёт цепь
  `group_all`, разрешающую 80/443 **от любого хоста инвентаря** (IoT, камеры, guests), и она первая по сортировке —
  молча обнуляет точечные `*_to_internet` остальных групп. Если web-egress по умолчанию не задуман — убрать.
- **`roles/firewall/handlers/firewall.yaml:2-9`** — задача `nft --check` без `failed_when: false`: при битом
  ruleset плей падает в обработчике, переменная `firewall_success` — мёртвый код (её условие недостижим); `shell`
  без `changed_when: false` — всегда changed. Лучше: `validate: "nft --check -f %s"` на template-задаче
  (`main.yaml:67`), чтобы плохой ruleset вообще не попадал на диск, и reload не мог пропустить битый конфиг.

### MEDIUM

- `nftables.rules.j2:117,138` — политика группы берётся от **алфавитно первого хоста** группы
  (`hostvars[group_hosts|first]`) — если он не наследует `*_to_internet`, правила всей группы исчезают без ошибки.
- `nftables.rules.j2:197-208` — смешаны `merged_vars.*` и «голые» `networks`/`network_services`/`slaac_services`
  из `vars_files` — корень CRITICAL-1; `merged_vars.tor` — скрытая зависимость от defaults роли tor; общий ключ
  `config` (`defaults/main.yaml:4`) стоит переименовать в `firewall_config` (коллизии в merged_vars real).
- `nftables.rules.j2:259` — `external_interface.ip.ipv6 is defined` бросает UndefinedError, если ключа `ip` нет
  вообще (цепочка на отсутствующем dict — исключение). → `(x.ip | default({})).ipv6`.
- `group_vars/ios.yaml:4-27` — `services` задан словарём с internal name/ports, шаблон же итерирует имена и берёт
  порты из `network_services`: работает случайно (обход dict по ключам), inline-порты игнорируются. → список имён.
- `templates/usr/local/bin/provider_change.sh.j2:5-6,11,19` — хардкод адресов провайдеров, противоречащий
  переменным (`109.168.144.155` — адрес сети /30 из `raw_home_networks`, не peer). → `networks.*`, `set -euo pipefail`.
- `templates/usr/local/bin/route-tables-reload.sh.j2:6-11` — `ip route/rule add` без `replace` (второй запуск =
  «File exists»); скрипт не вызывается ни юнитом/таймером — policy routing только вручную.
- `tasks/main.yaml:38-43` — каталогу `/etc/nftables` выставлен `mode: 0644` (нет x-бита, traversal сломан; для
  каталога нужно 0755).
- `templates/usr/local/bin/firewall-blackhole.sh.j2` — не устанавливается (нет в loop `main.yaml:57-63`) и сломан
  внутренне (`command=$1`, функции берут `$2`; ветки `unban`/`flush` зовут несуществующие функции). Удалить или починить.
- `host_vars/gate/firewall.yaml:27-39,46-57` — `dns_external` (53/853) и `ssh_external` (22) от **любого**
  источника на всех внешних интерфейсах; `limit rate` — не контроль доступа. Проверить, что bind не рекурсирует
  наружу (иначе открытый резолвер-усилитель); SSH ограничить адресами управления.

### LOW

- `nftables.rules.j2:315-326` — неиспользуемая переменная цикла (второй интерфейс probe-* даст дубль правил).
- `nftables.rules.j2:306` — `table mangle` без семейства → implicit `ip`: fwmark-маршрутизация только IPv4.
- `templates/usr/local/bin/firewall-mon.sh.j2:12,16` — ленивые квантификаторы `+?` в `sed -r` (ERE их не
  поддерживает) — скрипт не матчит ничего; переменные без кавычек.
- `tasks/main.yaml:15-35` — `with_items`; sysctl-ключ по подынтерфейсу `bridge_rt_0` без проверки наличия моста.
- Мёртвые переменные: `group_vars/devices.yaml` (группа закомментирована), `group_vars/without_internet.yaml`
  (полностью закомментирован), `ballance.mark.*` (реальные метки — `route_table` 100/101); неиспользуемые сервисы
  `dune_awakening_*`, `mqtt` в `vars/network_services.yaml`.
- Опечатки-имена: цепь `ipv6_spetial`, `probes_queryes`.
- `roles/firewall/defaults/main.yaml` — закомментированная `filename`; нет `meta/main.yaml` при неявных
  зависимостях (portage, systemd_unit, lookup'ы nft/ship, vars_files); `chain output policy accept` — исходящий
  трафик шлюза не контролируется.

### Резюме

Роль содержательная (атомарный `nft -f`, pre-check, генерация сетов из inventory, анти-спуф/netscan-защита), но
её зона применимости — только `gate`, а подключена она и `servers_linux`, где неработоспособна (нет
`network_services`, нет `ifname`). Много латентных дефектов, которые сработают при первом изменении данных.
Приоритет: ограничить область роли → вынести `network_services` в group_vars → починить анти-спуф для CGNAT и
`reload()` в firewall-manager.sh → заменить handler-проверку на `validate:`.

---

## Часть E: система/Gentoo (portage, packages, kernel, grub2, ly, locale, systemd_unit, hostname, homed, nsswitch, sudoers, users, system_user, video, portage_package.py)

Проверено вручную: Zigbee-ключ в `roles/homed/defaults/main.yaml:15` plaintext; `get_url` ebuild без `checksum` +
`shell: ebuild … digest` от root; у `roles/kernel` нет каталога defaults, при этом роль включена в
`deploy-linux-servers.yaml:14` (cephos); `roles/video/tasks/main.yaml:4,8` читает `merged_vars.hardware.video`
без default; `GRUB_DISABLE_OS_PROBER=1`; `locale.gen.j2` читает сырую `locale.list`.
Поправка к отчёту агента: в `roles/sudoers/tasks/main.yaml:22` `validate: visudo -cf %s` **есть**; отсутствуют
только `owner/group/mode` — пункт ниже в исправленном виде.

### CRITICAL

- **`roles/system_user/tasks/setup_user.yaml:15`** — фолбэк пароля сервисных учётек:
  `user.password | default((user.name + default_salt) | md5) | password_hash('sha512', default_salt)`: пароль зависит
  **только от имени** и одного глобального salt. Утечка salt (vault-дамп, бэкап, `dump-merged-vars` в /tmp 0644) =
  офлайн-восстановление паролей **всех** демонов на **всех** хостах; одноимённые учётки идентичны везде. Фолбэк
  реально срабатывает: klipper, octoprint, observer, neolink, onvif_srvd, v4l2rtspserver, videostreamer,
  mikrotik_exporter пароль не передают. → убрать фолбэк: обязательный vault-пароль или заблокированный
  (`'!'`/`password_lock: yes`); демонам пароль не нужен.
- **`roles/users/tasks/main.yaml:5`, `roles/system_user/tasks/setup_user.yaml:15` — нет `no_log`** (на весь репо
  `no_log` ровно в одном месте — `roles/nginx/tasks/main.yaml:53`): хеши паролей, включая **root всех хостов**,
  попадают в `-v`/логи/CI. → `no_log: true` + `loop_control.label`.
- **`roles/homed/templates/etc/homed/homed-{cloud,web,zigbee,custom}.conf.j2` + задачи Install** — пароль MQTT,
  логин/пароль веба, `token`/`uniqueid` облака пишутся `template:` **без `mode`** (→0644), без `no_log`, плюс
  `[diff] always=yes` → секреты печатаются в stdout. → 0640+группа, `no_log`, `diff: false`.
- **`roles/homed/defaults/main.yaml:15`** — действующий Zigbee-ключ сети
  `homed_zigbee_key: "0x123456789abcdef00fedcba987654321"` (похож на дефолтный из документации) plaintext в git —
  прямое нарушение секрет-политики AGENTS.md. → vault + **ротация ключа сети**.
- **`roles/portage/tasks/install_ebuild.yaml:23-40,67-72`** — ebuild/files скачиваются с произвольного GitHub-url
  **без checksum/подписи** (uses: smartctl_exporter, mikrotik_exporter, nftables_exporter) и
  `shell: ebuild … digest` исполняет их как код от root. Компрометация любого из репо = произвольный код от root
  на всех Gentoo-хостах (тег `packages`). → `checksum:` или хранение ebuild в `files/`, `command:` вместо `shell:`.

### HIGH

- **`roles/video/tasks/main.yaml:4,8`** — `when: '"nvidia" in merged_vars.hardware.video'` падает на хостах без
  `hardware.video` (dlb, spc-qemu-br): ключ `hardware` приходит только из defaults `smartctl_exporter` (там лишь
  `storage`), а video включена всей `workstations_linux` без `when` (`deploy-linux-workstations.yaml:29`).
  → свой defaults + `| default([])`.
- **`roles/kernel/` — нет `defaults/main.yaml`** (проверено: только tasks/templates), шаблон читает
  `kernel.genkernel.enabled` без default; роль подключена к `servers_linux` (`deploy-linux-servers.yaml:14`), где
  `kernel` не определён → `'kernel' is undefined` на cephos. Плюс `lineinfile` на `/usr/src/linux/.config` с
  `create: yes` и без гейта Gentoo/существования `/usr/src/linux` → может породить трёхстрочный «конфиг».
- **`roles/kernel/templates/usr/src/build.sh.j2`** — сборка ядра → `modules_install` → `grub-mkconfig` без проверок:
  место в /boot, наличие initramfs (при `genkernel.enabled: no` ядро без initramfs на btrfs не смонтирует root),
  rc последних команд, относительный `cd linux`. Сценарий «незагружаемый хост без отката» — ровно то, о чём
  AGENTS.md. → `set -euo pipefail`, проверка vmlinuz+initramfs до перегенерации grub.
- **`roles/portage/tasks/install_ebuild.yaml:31,41,72`** — `get_url` и `copy` пишут **один register**
  `r_need_reinit_ebuild`: в url-ветке skipped-задача затирает его `changed:false` → `ebuild digest` не обновляет
  Manifest после смены ebuild → portage отклоняет пакет.
- **`roles/sudoers/tasks/main.yaml:16-22`** — `%wheel ALL=(ALL) NOPASSWD: ALL` правится `lineinfile` прямо в
  `/etc/sudoers`: `validate: visudo -cf` есть (проверено), но нет `owner/group/mode` (созданный файл получит umask,
  sudo требует 0440). NOPASSWD для всей wheel = root при компрометации любой пользовательской учётки.
  → `sudoers.d/90-wheel` 0440 + точечные NOPASSWD-команды.
- **`library/portage_package.py:389-406,420`** — без USE-дельты модуль **удаляет** все строки `^cat/pkg` в
  `package.use/`/`package.accept_keywords/` (включая рукописные/autounmask) без `backup`; `state: absent` =
  `emerge --unmerge` без гейта `@system`/зависимостей. → маркер своих строк, явный depclean шагом.
- **`roles/portage/tasks/main.yaml:2-10` + `make.conf.j2:10,15`** — первый шаг требует `cpuid2cpuflags`, который
  ставится только ниже списком пакетов (bootstrap на свежем хосте падает); sed срезает только `CPU_FLAGS_X86:`
  (на aarch64 строка `CPU_FLAGS_ARM:` попадёт в X86-флаги); `CHOST` = «x86_64 или i686».

### MEDIUM

- `roles/grub2/templates/etc/default/grub.j2:49` — UEFI-склейка `video=efifb:1920x1080-16` невалидна для efifb;
  при `resolution: auto` → `efifb:auto-auto`. Молча не работает.
- `roles/grub2/templates/etc/default/grub.j2:105` — `GRUB_DISABLE_OS_PROBER=1` ничего не отключает (скрипт ждёт
  `true`; проверено). → `true`. Плюс: переменная `grub2.theme` не используется, тема не деплоится; handler
  `grub-mkconfig` без бэкапа и дублируется ролью kernel.
- **`roles/systemd_unit/tasks/setup_service.yaml:49-50`** — дефолты `enabled: False`, `state: 'stopped'`: забывшая
  `state` роль **останавливает** сервис; `enabled: yes` без `wanted_by` → enable статичного юнита падает;
  `daemon_reload` только на ветке restart; `state: reloaded` падает на неактивном сервисе; маскирование `replaces`
  под `ignore_errors` необратимо; `PIDFile` для всех типов; `Restart=always` дефолт;
  `template.path.j2:2` читает `timer.description` — setup_path сломан (вызовов пока нет).
- **`roles/locale/templates/etc/locale.gen.j2:4`** — сырая `locale.list` (проверено) vs `merged_vars.locale` в
  остальных местах: merged_vars **объединяет** списки, обычная переменная **замещает** → рассинхрон
  `/etc/locale.gen` и `/etc/locale.conf` при правке в host_vars. Плюс бесполезный на Gentoo `/etc/default/locale`.
- **`vars_plugins/merged_vars.py` (дополнение к глобальному слою)** — живые коллизии: `portage` (packages+portage),
  `windows` (packages+windows_oem/tune), `dist_difference` (nginx+node_exporter); пустой ключ `portage.directoryes:`
  даёт warning каждый прогон; `_combine_dicts` мутирует `low` (deepcopy-инвариант не закреплён тестом).
- `roles/portage/tasks/main.yaml:29-56` — теги режут роль пополам: `--tags portage` перепишет make.conf без
  пакетов; `--tags packages` поставит пакеты со старым make.conf (конфликт с точечными прогонами AGENTS.md).
- `roles/homed` — deprecated `apt_key` без fingerprints, `apt: state: latest` ×4, Debian-only роль без гейта
  `ansible_os_family`, `synchronize: delete: yes` по рабочему каталогу zigbee-устройств.
- `roles/hostname/tasks/main.yaml:3-10` — `stdout_lines[0]` без guard, `networks.home.domain` без default и без
  кавычек в `shell:`, нет `changed_when`.
- `roles/nsswitch/templates/etc/nsswitch.conf.j2:4-8` — legacy `compat` + `resolve` без установки libnss_resolve;
  роль только на workstations → дрейф с gate/серверами.
- `roles/users/tasks/main.yaml` — жёсткий `/bin/zsh`; `groups` без `append: yes` стирает ручные supplementary-группы;
  запись без `groups` (gate_users[0]) → undefined в `join`; authorized_key только добавляет; один salt на все хосты.
- `library/portage_package.py` — `host_arch()` = `x86` для всего не-x86_64; regex не матчит autounmask-атомы
  (`>=cat/pkg-1.2` переживают удаление); `EMERGE_CHANGED_RE` не видит бинарные установки; name, начинающийся с
  `-`, уйдёт в emerge как опция; check-mode ветки absent всегда changed.
- `roles/portage/tasks/prepare_portage.yaml:11-27` — `state: directory` упадёт, если путь существует как файл
  (после `--autounmask-write`); «Принимаем все лицензии» = `*/* *` без обсуждений.
- `portage-update.yaml` дёргает `layman -fS`, когда портж-дефолты держат layman `state: absent`.

### LOW (сжато)

- `system_user`: пустой `groups` = «удалить из всех групп»; `ignore_errors` в check-mode прячет реальные ошибки.
- `portage_package.py`: `module._diff` (приватный API); запись лога без try/except в error-пути; докейдж
  «каждый вызов = `emerge --newuse --update`».
- `install_ebuild.yaml`: `ignore_errors: {{ ansible_check_mode }}` вместо `check_mode: false`, shell без changed_when.
- `make.conf.j2`: `MAKEOPTS -j` без `-l`; устаревшие `LINGUAS`/`GRUB_PLATFORMS`; no-op `PORTDIR_OVERLAY`;
  `masters = gentoo` в 2 местах.
- `systemd_unit`: tmpfiles дублирует каталоги setup_service; таймеры без `AccuracySec`/`Persistent`.
  `ly`: обязательный `box_title` без дефолта, нет handler на смену config.ini.
  `locale/handlers`: `locale-gen` без changed_when и без объявления пакета.
- Нет `meta/argument_specs.yml` ни у одной роли с dict-контрактами; у `system_user` вообще нет `tasks/main.yaml`.
- Опечатки-протокол: `directoryes`, `sequrity`, «Замоминаем», «Инициализвция», «Внеролевые», «Привелигелируем».
- В `vars/vault.yaml` рядом с шифрованным — **закомментированные plaintext-пароли** (root, сервисные): внутри
  vault формально не нарушение, но при любом decrypt-в-лог/дампе = утечка. Вынести в менеджер паролей.

### Резюме по ролям (система/Gentoo)

| Роль | Оценка | Главное |
|---|---|---|
| portage | рабочий каркас | bootstrap cpuid2cpuflags, ebuild без checksum (RCE-цепочка), register-bug digest |
| packages | ок | конфликт ключа `portage`; win `state: latest` |
| kernel | самая рискованная | нет defaults (падает на cephos), build.sh без проверок |
| grub2 | близко к ок | невалидный efifb, OS_PROBER=1, нет бэкапа grub.cfg |
| systemd_unit | универсально, ловушки | дефолт stopped, daemon_reload не везде, необратимый mask |
| homed | секреты повсюду | Zigbee-ключ в git, 0644+diff, apt_key/latest, rsync --delete |
| users/system_user | предсказуемые пароли | md5-фолбэк, нет no_log, groups без append |
| sudoers | работает | NOPASSWD ALL в /etc/sudoers без mode |
| locale/nsswitch/hostname/ly | рабочие, шероховатости | сырая locale.list, compat NSS, хрупкий hostname |
| video | тривиальна | падает без hardware.video |
| portage_package.py | аккуратный модуль (76 тестов) | деструктивное удаление чужих строк, host_arch |

---

## Часть B.2: рабочие станции — детальный повторный проход

Второй, более глубокий проход по 8 workstation-ролям (снапшот после ваших правок hy3 — следов `hyprpm`/
`hy3_user.yaml` не осталось, порт на системный пакет выглядит корректным). Проверено вручную: отсутствие
`on_window_focus` в `awesomewm.code` при `require` в rc.lua; `git@github.com` у kitty; списочная форма `use:` у
Mesa при dict-ридере `install_package.yaml:7-8`; присваивание `alsa_monitor.rules = {` в `20-priority.lua.j2:1`
против `table.insert` в `10-disable-nvidia.lua.j2:14`.

### CRITICAL

- **`roles/awesome/defaults/main.yaml:5-13` + `files/home/awesome/rc.lua:24,222`** — `rc.lua` делает
  `require("on_window_focus")`, но модуля нет в списке `awesomewm.code`, а `user_part.yaml:22-29` копирует строго
  файлы из `code` → `module 'on_window_focus' not found`, старт awesome падает. Добавить в список.
- **`roles/pipewire/templates/etc/wireplumber/main.lua.d/20-priority.lua.j2:1`** — присваивание
  `alsa_monitor.rules = {…}` **затирает** правило из `10-disable-nvidia.lua.j2:14` (`table.insert` того же
  `alsa_monitor.rules`; скрипты `main.lua.d` выполняются по алфавиту) → отключение HDMI GA104 теряется. → `table.insert`.
- **`roles/xorg/tasks/main.yaml:45-71` + `roles/awesome` для dlb/spc-qemu-br** — `merged_vars.xorg.*` (options/
  monitors/videocards) не определены для `dlb`, `spc-qemu-br` (в host_vars только `network`), в defaults роли
  этих ключей нет → падение `when: merged_vars.xorg.monitors | length > 1`; per-host `defines.j2.lua` есть только
  для spc/wpc/eee-linux → awesome падает на остальных. → выводы dlb/spc-qemu-br из `workstations_linux` или
  дефолты/`is defined`-защиты.

### HIGH

- **`loop: "{{ users }}"` без `loop_control.label`** в 7 местах (hyprland main/log_part, xorg, awesome, wayland,
  kitty, flameshot): `users` раскрывается в `*_users` из vault с полями `password:` → прогон с `-v` или любой
  failed-задачей печатает хеши паролей. Добавить label.
- **`roles/pipewire/templates/.../10-disable-nvidia.lua.j2:2-8`** — все `disabled_devices` внутри одного
  match-списка, а элементы match-списка в wireplumber комбинируются И → со вторым отключённым устройством правило
  не матчит ничего (сейчас спасает единственный элемент в host_vars). Отдельное правило на устройство.
- **`roles/pipewire` формат конфигов** — `main.lua.d/*.lua` с `alsa_monitor.rules`/`default_node.rules` — API
  WirePlumber **0.4**; в 0.5 (актуальный Gentoo) читаются `wireplumber.conf.d/*.conf` (`monitor.alsa.rules`).
  Если на spc 0.5 — вся маршрутизация молча не применяется; `10-default-nodes.lua.j2` вообще никем не вызывается.
  Проверить `wireplumber --version`, при 0.5 мигрировать.
- **`roles/kitty/defaults/main.yaml:6`** — `themes_repo: git@github.com:dexpota/kitty-themes.git` (SSH для
  публичного репо): git-задача требует ключа у каждого пользователя, падает на свежем хосте. → https.
- **`roles/xorg/tasks/main.yaml:15`** — `use: [vulkan, …, -lm-sensors]` **списочной** формой;
  `portage/tasks/install_package.yaml:7-8` читает только dict `use.enabled/disabled` → флаги Mesa (включая
  `-lm-sensors`) молча не применяются. Единственный списочный `use:` в репо → к dict-форме; assert на тип в install_package.
- **`roles/flameshot/templates/home/hypr/flameshot.lua.j2:1`** — `require("lib/process")`: модуль деплоит другая
  роль (hyprland), а `require` ищет по `package.path`, куда `~/.config/hypr` не входит (везде остальное — `dofile`).
  Ошибка Lua обрывает dofile-цепочку `hyprland.lua.j2:114` → `windows-rules`/`x11`/`animations`/`autostart` не
  загрузятся. → `dofile(conf_root .. "/lib/process.lua")` + свой файл у роли flameshot.
- **`roles/awesome/tasks/user_part.yaml:31-40` vs `:62-68`** — `themes/default/theme.lua` пишется до появления
  каталога (его создаёт только последующий `synchronize`) → на чистом хосте template падает.
- **`roles/pulseaudio/tasks/main.yaml:14`** — `media-sound/pulseeffects` переименован в `media-video/easyeffects`
  и удалён из дерева; `pavumeter` мёртв; USE `webrtc-aec/equalizer/gconf/lirc` в актуальных эбилдах отсутствуют →
  задача установки падает на всех X11-станциях.

### MEDIUM

- `hyprland.lua.j2:114` — безусловный `dofile(…/flameshot.lua)` при роли flameshot, идущей **после** hyprland →
  `--tags hyprland` на новом пользователе = нестартующая сессия. → `pcall(dofile,…)` или порядок/общая генерация.
- `hyprland/defaults/main.yaml:97-98` — `window_cycle` и `window_cycle_top` оба ALT+Tab → второй бинд перекрывает
  первый. Развести модификаторы.
- `hyprland/defaults/main.yaml:94-96` — в незакоммиченном порте `move_window`/`resize_window` потеряли `drag: true`,
  `float_window` — `mouse: true`; без `mouse` бинд `mouse:*` не мышиный → перетаскивание/ресайз под вопросом.
  Проверить на spc после порта.
- `workspaces.lua.j2:8` — `default = true` у **всех** 4 воркспейсов монитора (бывает один). `loop.first`.
- `autostart.lua.j2:13` — `w.title .. w.class` без `or ""` → nil-конкатенация на окнах без class/title.
- `scripts/wallpaper-change.sh.j2:24` — `hyprctl hyprpaper unload "$current_wallpaper"`, а заполнена
  `prev_wallpaper` → старое обои не выгружается, preload накапливает (таймер каждые 60-120 с).
- `hyprpaper.conf.j2:4` — preload обоев темы без stat-проверки существования → hyprpaper не стартует целиком.
- `files/home/hypr/waybar/network.json:4` (`internal_0`) и `temperature.json` (8 путей
  `/sys/class/hwmon/hwmon4/...`) — хост-специфика в статичном `files/`; hwmonN непостоянен. В переменные + шаблон.
- `tasks/main.yaml:11-13` + `log_part.yaml` — при `logging.enabled: false` уже развёрнутые tmpfiles/logrotate не
  удаляются (в отличие от аккуратного удаления layout.hy3.lua).
- `roles/wayland/defaults/main.yaml` — нет дефолтов `wayland.monitors`/`wallpapers_dir`, которые требуют hyprland/
  kitty/flameshot → чужие check'и падают «сырым» undefined; в `required_paths` нет `hyprland-share-picker`
  (зашит в пикер `xdg-portals-share-picker.j2:24`).
- `roles/pipewire` — конфиг DGX безусловно, `default_nodes/disabled_devices/priority_devices` без дефолтов
  (второй wayland-хост падает), `hw:2` — непостоянный номер карты.
- Конфиги `/etc/pipewire`, `/etc/wireplumber`, `/etc/pulse`, `/etc/X11`, `/etc/lightdm`, `/etc/sddm.conf`
  применяются в живой стек без единого handler/подсказки о перезапуске сессии.
- `roles/xorg` — ставятся и lightdm, и sddm, конфиги обоих, но ни один DM не выбирается/не включается;
  Autologin в sddm.conf конфликтует с lightdm.
- `roles/pulseaudio` — 4 шаблона без единого Jinja (замороженные upstream-копии, перекрывают пакетные),
  `client.conf` — no-op из комментариев, `module-console-kit` для удалённого из дерева console-kit, пустой defaults.
- `openspec/specs/workstation/pipewire/spec.md:17,24` ссылается на `merged_vars.pipewire.alsa_conf/wireplumber`,
  которых в коде нет (`dgx/default_nodes/...`) — спека разошлась.
- Дублирование: `check.yaml` ×5, `load_theme.yaml` ×4, GTK-шаблоны xorg↔wayland; тема лежит в hyprland, а читают
  wayland/kitty/flameshot → перенести в `group_vars/workstations_wayland` + общий каталог.
- `roles/awesome/tasks/main.yaml:12-13` ставит flameshot/kitty с другими USE, чем профильные роли (один атом —
  два владельца); `defines-global.j2.lua` берёт число мониторов из `xorg.options.init_order`, расстановку — из
  per-host defines (два источника); `host_vars/spc/xorg.yaml` — мёртвые данные (spc теперь wayland).

### LOW

- `files/home/hypr/hyprfocus.lua` (подключён только закомментированной строкой) и неиспользуемый
  `waybar/pulseaudio.json` — `copy` без delete, удалить из `files/`.
- `required_binaries` включает необязательное (telegram-desktop, openrazer, polychromatic, blueman) — assert
  валит роль на хосте без Razer; при этом не проверяются реально используемые `helvum`, `gsettings`/`gdbus`.
- `_style.css.j2:9-10` — комментарии «github-dark/Comfortaa» вне темы; `awesome/files/_unused/*` (7 файлов),
  мёртвая переменная `notify.icon_size`, глобальная `switcher` в rc.lua.
- `awesome/tasks/main.yaml:26-44` — get_url zip без checksum; `xorg/tasks/main.yaml:42-43` — leftover debug
  дамп всего `merged_vars.xorg`; `xorg/tasks/user_part.yaml:4` — `src: "templates/…"` двойной префикс;
  `flameshot/tasks/main.yaml:3` — include по дистрибутиву без fallback; `flameshot.ini.j2:15` — жёсткий `/home/...`;
  `kitty git` без version/depth (палитра за HEAD) + смешанная тема Wez/github-dark; `minimal_vt` → `minimum_vt`;
  bare-имена модулей рядом с FQCN, непоследовательный `become`.

### Резюме B.2

hyprland — лучшая роль группы (переменные вместо хардкода, assert'ы, чистый порт hy3). Критические дефекты
сосредоточены в awesome (недеплоимый модуль, порядок задач темы, отсутствие данных для половины группы) и
pipewire (перезапись правил, AND-семантика matches, вероятный нечитаемый формат на WirePlumber 0.5). kitty —
один блокер (SSH-url). pulseaudio — устаревшая (несуществующие атомы). Flameshot→hyprland кросс-ролевой
`require` — самая опасная строка стека.

---

## Часть G: сервисы/прочее (minecraft, nodered, wiki, keepass, mariadb, apcupsd, boinc, cameras_site, bluetooth, factorio, mikrotik, windows_oem, windows_tune, htop, zsh)

Проверено вручную: `ops.json.j2` — `minecraft_admins` вычисляется, но цикл по **всем** users с level 4; RCON
`25575` в списке внешних интерфейсов `host_vars/gate/firewall.yaml:93-100`; `~` в `stat/copy/replace` у zsh;
`item.data|default(None)` в windows_tune; `apcupsd -b --pid-file --config-file` в ExecStart; манифеста коллекций
(`requirements.yaml`) в репо нет.

### CRITICAL

- **`host_vars/gate/firewall.yaml:93-100`** — **RCON-порт Minecraft 25575 открыт на всех внешних интерфейсах**
  (external_kis/he/rt). RCON — plaintext-консоль с паролем: перебор/снифф = полный контроль сервера. Убрать 25575
  из внешних правил (оставить `internal`) или выключить RCON.
- **`roles/minecraft/templates/opt/minecraft/ops.json.j2:1-9`** — переменная `minecraft_admins` вычисляется и **не
  используется**: цикл идёт по всем `merged_vars.minecraft.users`, каждому `"level": 4`. Любой игрок whitelist
  (Chief_Garibaldi, Depish — `admin: no` в defaults:96-104) получает OP-4 (`/stop`, `/ban`, `/op`). → `{% for user in minecraft_admins %}`.
- **`roles/factorio/tasks/mod_install.yaml:61-93`** — креды factorio.com во всех каналах утечки сразу: `uri` без
  `no_log`; токен+логин в query-строке `get_url` (URL печатается в результате — см. также глобальный слой); токен
  в `/tmp/factorio_login.key` на контроллере без `mode` (0644-по-umask). → no_log, 0600, заголовок Authorization.
- **`roles/mikrotik/tasks/execute-command.yaml:7,31` + `main.yaml:3`** — `routeros_command`/`routeros_facts`
  принадлежали `community.network` и **удалены из него в 5.0.0**; в ansible-core 2.19 их нет, манифеста коллекций
  в репо нет (проверено) → «couldn't resolve module 'routeros_command'», вся роль (7 устройств mikrotik)
  неработоспособна. → `requirements.yaml` + `community.routeros` + `community.routeros.command/raw`.
- **`roles/cameras_site/tasks/camera.yaml:3`** — `cameras_secrets[...]` для всех камер со `stream_paths`, но
  секретов в vault нет для `ip-camera-cube/-garage/-gate` (есть только 6 ключей) → роль на gate
  (`deploy-gate.yaml:49`) падает с «dict object has no attribute 'ip_camera_cube'» (тот же класс ошибки, что в
  `video_processing` — Часть F). → секреты или guard; не падать на отсутствующей камере.

### HIGH

- **`roles/minecraft/tasks/main.yaml:79-82`** — `lineinfile` в `server.properties` без `create: yes`: на чистом
  хосте файла ещё нет (его создаёт сервер, стартующий строкой 155 позже) → fatal при первой установке; без
  `owner/mode` файл root/0644, сервер не может его перезаписать.
- **`roles/minecraft/tasks/main.yaml:119`** — `rcon.password` без `no_log` + `[diff] always` → пароль RCON в
  логах/терминале и в world-readable `server.properties`.
- **`roles/minecraft/tasks/main.yaml:139-153`** — `ops/whitelist/banned-*.json` шаблонами с notify-restart: их же
  переписывает живой сервер → каждый прогон changed → рестарт сервера **и откат in-game банов**.
- **`roles/factorio/tasks/main.yaml:26-37`** — `unarchive` бинарника сервера с **`validate_certs: no`** (MITM →
  код от пользователя factorio) и без `creates:` → всегда changed → рестарт сервера каждый прогон.
- **`roles/factorio/tasks/main.yaml:39-50` + `server-settings.json.j2:18-19,24`** — логин/пароль factorio.com и
  `game_password` в файле 0644, задача без no_log (diff always).
- **`roles/cameras_site/tasks/camera.yaml:29-32`** — RTSP-креды в `ExecStart` юнитов 0644 + `/proc/cmdline`
  (`ps aux`) → viewer-доступ ко всем камерам любому локальному пользователю. → EnvironmentFile 0600/LoadCredential.
- **`roles/systemd_unit/tasks/setup_service.yaml:3-8`** — env-файл `/etc/default/<unit>.env` **всегда 0644**: для
  nodered это MQTT-пароль + два telegram-токена + Yandex OAuth (`nodered/tasks/main.yaml:60-66`). Одна правка
  `mode: 0600` чинит все роли-потребители.
- **`roles/apcupsd/tasks/main.yaml:46-51`** — `ExecStart=/sbin/apcupsd -b --pid-file … --config-file …`: apcupsd
  понимает только `-c/-p/-b` (длинные опции не поддерживаются), а `-b` демонизует процесс при шаблонном
  `Type=simple` → systemd считает главный процесс мёртвым и крутит рестарты. Проверить `systemctl status
  apcupsd-daemon` на gate; → `type: forking`, убрать `-b`.
- **`roles/nodered/tasks/main.yaml:12-31`** — установочный скрипт node-red без `creates:`/changed_when →
  **перестановка Node/Node-RED каждый деплой**; `become_user: iot` там, где скрипту нужен root; `replaces:
  [nodered]` маскирует не тот юнит (установщик создаёт `node-red.service` — конкуренция за 1880).
- **`roles/zsh/tasks/main.yaml:15-30`** — `stat`/`copy` с `~`: тильда в этих модулях не раскрывается (проверено),
  `src: ~/.oh-my-zsh/templates/…` резолвится на **контроллере** → guard `not stat.exists` всегда истинен, copy
  падает/создаёт литеральный каталог `~`. Явный `{{ item.home }}/.zshrc` + `remote_src`.
- **`roles/zsh/tasks/main.yaml:42-49`** — `replace` построчный, многострочный `plugins=( … )` не матчится →
  плагины не ставятся никогда (TODO в строке 41). → template/blockinfile.
- **`roles/mikrotik/tasks/setup-packages.yaml:2-17` / `setup-ntp.yaml:12-20`** — идемпотентность на строковом
  сравнении с `print detail`:RouterOS 7.x печатает `enabled: true` (не `yes`), `primary-ntp/secondary-ntp`
  заменены `servers/boot-server` → вечный «changed»/ошибки set; смена пакетов без reboot не применяется, перезагрузки нет.
- **`group_vars/workstations_windows.yaml:2-6`** — WinRM HTTP 5985 + NTLM без шифрования (учётки админа и
  содержимое задач по ЛС); `ansible_ssh_port` — устаревший алиас. (Дубликат глобального слоя — здесь подтверждаются
  детали: `ansible_winrm_message_encryption` не выставлен, RDP/NLA роли не трогают.)

### MEDIUM

- `roles/minecraft/defaults/main.yaml:2` — `java_max_memory = 10737418240` подставляется в `-Xmx` без суффикса →
  байты (10 GiB, случайно ок, но задумано непонятно что); `-Xmn` конфликтует с G1NewSizePercent;
  `-XX:-UseBiasedLocking` удалён в JDK15+; жёсткий `/opt/openjdk-bin-17/bin/java` (tasks:173).
- `roles/minecraft/tasks/main.yaml:81` — `regexp: "^{{ item.name }}="` с точкой как wildcard (`query.port`);
  defaults:89-104 — ники с двумя UUID (offline/online) → дубли в whitelist/ops; устаревшие параметры
  (`max-world-size`, `level-type: default`), `max-tick-time: -1` отключает watchdog;
  `/var/log/minecraft` мёртвый.
- **`roles/wiki`, `roles/keepass`, `roles/boinc`, `roles/mariadb` — мёртвые/недоделанные роли:**
  - wiki: `install_plugin.yaml`/`install_skin.yaml` — 0 байт, `wiki_version` не используется, в плейбуках роли нет;
    `upload/` 0755 owner wiki+group nginx — PHP писать не сможет;
  - keepass: каталог пуст полностью (keepassxc ставит awesome) — удалить;
  - boinc: 8 строк установки пакета с `unstable: yes`, ни пользователя, ни сервиса, ни вызова;
  - mariadb: только пакет; сервис не включается, hardening нет (default-конфиг Gentoo слушает `*:3306` **на
    шлюзе**), handler мёртв, БД/пользователей не создаёт никто → неиспользуемая слушающая поверхность на gate.
- `roles/apcupsd/templates/...apcupsd.conf.j2:14,293` — два `UPSNAME`; захардкоженные `BATTDATE 11/01/18`,
  `SENSITIVITY H`, LOTRANSFER/HITRANSFER под конкретную модель; имя хоста в общем шаблоне.
- `roles/cameras_site` (ещё): handler `restart all streams` мёртв; потоки сознательно `state: stopped` +
  `on_changed: stopped` → сайт пуст; страница камеры не воспроизводит — `querySelector("#videoPlayer")` vs
  `id="videoplayer"` (регистр) и CDN по `http://` на HTTPS-странице (mixed content); индекс ссылается на камеры без
  стримов; `v_camera.network | first` у ip-camera-street = Wi-Fi-адрес; ffmpeg-скрипт без `set -e`/цикла рестарта.
- `roles/bluetooth/tasks/main.yaml:19-23` — `enabled: yes` без `state: started` (сервис не поднят до reboot),
  notify почти не срабатывает; лишние `bluez-tools` USE `test-programs`, мёртвый `bluez-firmware`.
- `roles/htop` — `include_tasks` по дистрибутиву без fallback; `loop: users` без defaults → dlb/spc-qemu-br
  падают (те же жертвы, что в частях B/E); каталоги без mode; htoprc перезаписывает пользовательские правки.
- `roles/factorio` — self-`include_role` без `meta/allow_duplicates`; `version: latest` у ~40 модов без проверки
  совместимости с `factorio.version: 1.1.97`; чистка `{{ module.name }}*.zip` удалит архив мода-префикса
  (`alert-center` vs `alert-center-2`); пустые admins → `[""]`; роль на gate и wpc с идентичными defaults — два
  одинаковых публичных сервера с одной учёткой; `--verbose` без ротации.
- `roles/nodered` — handler мёртв, `working_dir: /home/iot` захаркожен при переменной `iot_user`, каталог
  пользователя не создаётся, nginx-прокси разворачивается до появления бэкенда.
- `roles/windows_tune` — pagefile `maximum: 200%` **на каждый диск** (C и D) → 2 файла по 2×RAM; без reboot и без
  удаления старых; `|int` при RAM<1000MB → 0; ключ `…\Policies\Microsoft\WindowsStore` неверный (нужен
  `…\Windows\WindowsStore`, имя `RemoveWindowsStore`) и противоречит комментарию; `default(None)` (Jinja-литерала
  `None` нет — нужен `none`) — проверено; `win_hostname` без учёта перезагрузки → вечный changed.
- `roles/windows_oem` — ключ `windows` конфликтует с windows_tune (merged_vars later-wins по алфавиту);
  `.xcf`-исходник в `files/`; персональный телефон в defaults.
- **`group_vars/mikrotik.yaml:7-10`** — `firewall.mikrotik_to_internet` не имеет потребителя (роль firewall —
  nftables/Linux): правило мнимое, вводит в заблуждение.
- **`vars_plugins/merged_vars.py:188-198`** — слияние списков только дополняет: **удалить элемент role-defaults
  из host_vars невозможно** (factorio.mods, minecraft.users, windows-tune списки). Практическое следствие для
  администрирования: «отключить мод/сервис» через inventory не работает. `MERGE_KEYS` по `name` склеивает
  разные объекты с одинаковым `name`.
- Все роли группы: нет `meta/main.yml` (зависимости = фактический порядок в плейбуке); нет манифеста коллекций и
  FQCN (`community.routeros`, `ansible.windows`, `community.mysql` и т.п. резолвятся на удачу).

### LOW (сжато)

- minecraft: `get_url force: yes` в /tmp без cleanup; `query.port` regexp без `regex_escape`.
- apcupsd: ~350 строк закомментированного upstream-комментария в шаблоне.
- cameras_site: `index.html.j2:6-8` фильтр по stream_paths; handler/defaults/loop-копипаст.
- htop/zsh: идентичные Debian/Ubuntu packages.yaml; git oh-my-zsh без depth/verify; старый URL robbyrussell.
- windows_oem: `win_regedit` без явного `type:`; mikrotik: README не про роль, debug-задачи печатают полные
  результаты команд (могут содержать конфиг с секретами).
- `test.yaml`/`show-info.yaml` — песочники в корне (уже в глобальном слое).

### Резюме по ролям (сервисы/прочее)

| Роль | Оценка | Главное |
|---|---|---|
| minecraft | работает, опасно | OP-4 всем, RCON в WAN, рестарт+откат банов каждый прогон |
| factorio | лучшая из game-ролей | validate_certs:no, токены в URL/выводе/0644, latest-моды |
| nodered | неидемпотентна | установщик каждый прогон; env 0644 с OAuth |
| cameras_site | падает + мертво | секрет-KeyError, креды в ps/0644, плеер сломан, streams stopped |
| mikrotik | сломана на 2.19 | нет routeros_command/манифеста коллекций |
| windows_tune/oem | рабочие, с дефектами | pagefile×диски, неверный policy-ключ, default(None) |
| mariadb | только пакет | слушает :3306 на gate без нужды; hardening нет |
| apcupsd | под вопросом | Type=simple + `-b` (демонизация) |
| zsh/htop | сырые | `~` в модулях, users без defaults (dlb/spc-qemu-br) |
| wiki/keepass/boinc | мёртвые | удалить или реализовать |
| bluetooth | полурабочая | enabled без started |

---

## 3. Итоговая сводка и приоритеты

### 3.1 Системные темы (повторяются в десятках мест — чинить классом, не точечно)

1. **Канал утечки «no_log + `[diff] always=yes`».** В репозитории ровно один `no_log` (nginx/ai), при этом
   парольные задачи (user/password_hash, htpasswd, lineinfile rcon.password, shell tor --hash-password, template с
   секретами, uri factorio) встречаются десятки раз. Один инвентаризационный проход `git grep -l
   'password\|token\|pw ' roles` + расстановка `no_log` закроет вопрос.
2. **Права файлов с секретами.** Дефолт `mode` (0644) для: grafana.ini, mikrotik_exporter.yaml, observer config,
   mqtt-exporter.yaml, 3proxy.cfg, pap/chap-secrets, homed *.conf, mosquitto auth.txt, yandex2mqtt config.js,
   factorio server-settings.json, minecraft server.properties, env-файлы `systemd_unit` (чинится одной правкой в
   setup_service.yaml), unit-файлы с кредами в ExecStart (v4l2rtspserver, cameras_site), скрипты video_processing.
   Правило: template-файл с `{{ *secrets* }}` = 0600/0640 — стоит вынести в AGENTS.md/spec.
3. **Секреты, лежащие в git в plaintext** (нарушение собственной секрет-политики — ротируются в первую очередь):
   API-ключ OctoPrint (`prometheus.yaml.j2:17`), Zigbee-ключ сети (`homed/defaults:15`), креды
   `admin:admin`/`viewer:viewer` (`videostreamer/tasks/main.yaml:46-48`), закомментированные plaintext-пароли в
   расшифрованном виде внутри записей vault (`vars/vault.yaml` комментарии), телефон в windows_oem.
4. **Предсказуемые пароли сервисных учёток**: md5(name+один-salt) (`system_user`), плюс один salt на все хосты в
   `users`. Демонам пароль не нужен вовсе (`!`/password_lock).
5. **Плейбуки ролей не самодостаточны**: роль ждёт `vars_files` конкретного плейбука (network_services у
   firewall), defaults чужих ролей (hardware у video, dist_difference у cameras_site/nginx), переменные, которых
   нет у части группы (users у htop/zsh, xorg.*, kernel у cephos). Класс лечение — defaults+assert в каждой роли,
   `meta/main.yml` с зависимостями, `argument_specs`.
6. **Нет манифеста коллекций/FQCN**: mikrotik уже сломана (удалённый `routeros_command`); на очереди —
   `apt_key` (deprecated), win_* и прочее. Нужен `requirements.yaml` (community.routeros, ansible.windows,
   community.mysql, ansible.netcommon, community.crypto…).
7. **Слияние списков merged_vars не даёт удалять** элементы role-defaults через inventory — задокументировать или
   добавить протокол удаления (например, `omit:<name>`-маркер).

### 3.2 Что делать в первую очередь (порядок)

| # | Действие | Почему |
|---|---|---|
| 1 | Ротация секретов из п.3 + перенос в vault | уже скомпрометированы объёмом доступа (git) |
| 2 | 3proxy `allow *` → allow по пользователям; 0600 | анонимный прокси/SOCKS на WAN прямо сейчас |
| 3 | Minecraft: OP-4 всем (`ops.json.j2`) + RCON 25575 из внешних правил | открытый RCON в WAN + полный доступ всем игрокам |
| 4 | Firewall: ограничить роль gate'ом; `network_services` в group_vars; анти-спуф CGNAT; handler→`validate:` | серверы без firewall; битый ruleset проходит на диск |
| 5 | sshd: `validate: sshd -t` | одновременный lockout 104 хостов при опечатке |
| 6 | `ForwardAgent=yes` убрать; WinRM → TLS/Kerberos | агент-ключи доступны каждой камере; NTLM без шифрования |
| 7 | `systemd_unit` env-файл → 0600; `no_log` инвентаризация | один патч снимает утечки во многих ролях |
| 8 | mariadb bind-address/выключить; prometheus admin API off; nginx fileshare auth | доступные поверхности в LAN |
| 9 | portage: checksum для ebuild (+перенос в files/), фолбэк system_user, gentoo-ключи zigbee | RCE-цепочки/предсказуемые пароли |
| 10 | Мелочь-гигиена: `state: latest` → present; qwe; пустые роли (keepass/boinc/wiki/openwebrx); dead host_vars; `GRUB_DISABLE_OS_PROBER=true`; ship.py/relative paths | снижает шум и случайные поломки |

### 3.3 Методология и ограничения ревью

- Прочитаны/просканированы: 16 плейбуков, 76 ролей (~450 yaml/j2), inventory, group_vars, host_vars (выборочно),
  vars_plugins/lookup_plugins/library, tools, tests, ansible.cfg. `--syntax-check` всех плейбуков; 76 unittest — OK.
- Все CRITICAL и большинство HIGH верифицированы вручную по месту (отмечено «проверено»); неподтверждённые
  пункты помечены «[не проверялось]»/«уточнено». Одно CRITICAL-утверждение агента (merged_vars не активирован)
  опровергнуто эмпирическим прогоном — не включено.
- Ревью статическое: конфигурация **работающих** хостов (фактические версии wireplumber/mikrotik/routerOS,
  состояние /etc/letsencrypt, наличие cephos.live на gate) не проверялась — по этим пунктам в отчётах стоят
  «проверить на хосте».
- Рабочее дерево менялось во время ревью (hy3-порт): часть снимков снята — см. пометки в Части B.
- Рекомендация по процессу: такие проходы удобно автоматизировать — ansible-lint + `no_log`/mode-правила в CI
  (репо уже имеет хуки и тесты) и периодический `secret scan` по истории.
