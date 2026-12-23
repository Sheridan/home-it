# deprecated.md — реестр устаревшего кода (статический аудит)

Реестр устаревших мест, обнаруженных **статическим аудитом** кода репозитория: устаревшие
модули и синтаксис ansible, устаревшие внешние инструменты и конфигурация, мёртвые ссылки
и осиротевший код, конфликты с каноном проекта. Источник записей для будущих change'ов
по починке (по образцу change'ов, на которые ссылается `DEPRECATION.md`).

**Соотношение с `DEPRECATION.md`.** `DEPRECATION.md` (корень repo) — реестр runtime-предупреждений
`DEPRECATION WARNING` из вывода прогонов ansible по spec `workflow/llm-operations` (правило 7
AGENTS.md). Этот файл — отдельный реестр для результатов статического аудита (решение оператора,
2026-12-22). Находки, дублирующие записи `DEPRECATION.md`, помечены перекрёстной ссылкой.

**Дата аудита:** 2026-12-22. **Окружение:** ansible-core 2.21.3; коллекции установлены
системно (`/usr/lib/python3.14/site-packages/ansible_collections`).

**Область:** весь код репозитория, кроме `legacy/` (по постановке задачи; legacy-роли
обслуживаются workflow'ом `workflow/legacy-roles`) и `openspec/` (спеки и история change'ов —
не код). `doc/` пуст.

**Методы аудита:**
- полный разбор всех `*.yaml`/`*.yml` (кроме исключённых каталогов): инвентарь модулей задач,
  целей `include_tasks`/`include_role`/`import_role` с проверкой существования файлов, ролей,
  `hosts`-паттернов, `vars_files`, `import_playbook`; ошибок разбора YAML нет;
- `ansible-playbook --syntax-check` всех 15 плейбуков корня (read-only);
- сверка найденных модулей с маркерами устаревшения в исходниках установленного ansible-core
  и коллекций (`ansible-doc`-разрешение имён, в т.ч. bare-имён в коллекции);
- grep по устаревшим паттернам: `include:`, `local_action`, `sudo:`, `merged_vars`, `| success`,
  `ansible_ssh_*`, python2-реликвии, устаревшие shell-команды в шаблонах и задачах;
- проверка осиротелости: роли/шаблоны/handlers/group_vars против inventory и ссылок из плейбуков.

**Формат записи:** источник (`файл:строка`), что устарело, причина/замена, дата обнаружения,
статус. Даты обнаружения — 2026-12-22, если не указано иное.

---

## 1. Устаревшие модули ansible (удаление объявлено в ansible-core 2.25)

### 1.1. `apt_key` и `apt_repository` — 4 роли, 8 мест задач

ansible-core 2.21 выдаёт:
`DEPRECATION WARNING: apt_key has been deprecated. Use deb822_repository instead. This feature
will be removed from ansible-core version 2.25.` (аналогично для `apt_repository`).

| Источник | Задача | Статус в `DEPRECATION.md` |
|---|---|---|
| `roles/mosquitto/tasks/main.yaml:3` | «Добавляем ключ репозитория» (repo.mosquitto.org) | запись 1 |
| `roles/mosquitto/tasks/main.yaml:10` | «Добавляем репозиторий» (repo.mosquitto.org/debian) | запись 2 |
| `roles/homed/tasks/main.yaml:3` | «Добавляем ключ репозитория» (apt.homed.dev) | запись 3 |
| `roles/homed/tasks/main.yaml:10` | «Добавляем репозиторий» (apt.homed.dev) | запись 4 |
| `roles/telegraf/tasks/Debian/packages.yaml:3` | «Добавляем ключ репозитория» (repos.influxdata.com) | **не зарегистрировано** |
| `roles/telegraf/tasks/Debian/packages.yaml:9` | «Добавляем репозиторий» (repos.influxdata.com/debian) | **не зарегистрировано** |
| `roles/telegraf/tasks/Ubuntu/packages.yaml:3` | «Добавляем ключ репозитория» (repos.influxdata.com) | **не зарегистрировано** |
| `roles/telegraf/tasks/Ubuntu/packages.yaml:9` | «Добавляем репозиторий» (repos.influxdata.com/ubuntu) | **не зарегистрировано** |

**Замена:** `deb822_repository` (ключ и репозиторий одной задачей, через `signed_by`).

**Замечание о лакуне реестра (правило 7 AGENTS.md).** Задачи telegraf не обнаруживаются
`--syntax-check`: их подключает динамический `include_tasks: "{{ ansible_distribution }}/packages.yaml"`
(`roles/telegraf/tasks/main.yaml:3`), а предупреждение об устаревшем модуле возникает лишь при
компиляции конкретной задачи. Правило 7 перехватывает только предупреждения, попавшие в вывод
прогона, — для мест за динамическими include работает лишь статический аудит.

**Статус:** починка — отдельными change'ами; telegraf-задачи также стоит добавить в план починки вместе
с записями 1–4 `DEPRECATION.md`.

## 2. Устаревшие внешние инструменты

### 2.1. `layman` — `portage-update.yaml:11`

```yaml
- name: Layman sync
  shell: layman -fS
```

`app-portage/layman` — проект с прекращённым развитием (в мире Gentoo его место занял
`app-eselect/eselect-repository`). Кроме того, задача противоречит
**собственному манифесту репозитория**: `roles/portage/defaults/main.yaml:12` требует
`{ name: app-portage/layman, state: absent }` — на хосте, соответствующем этому манифесту,
задача гарантированно падает (`layman` не установлен).

**Статус:** удалить вместе с судьбой плейбука `portage-update.yaml` (см. 6.1).

### 2.2. `git filter-branch` — `tools/remove-file-from-git-history.sh:10`

Разработчики git считают `git filter-branch` устаревшим (поддержка только в режиме bug-fix;
официально рекомендованная замена — `git filter-repo`). Дополнительно: скрипт жёстко задаёт
`refs/heads/master` (строка 9) — сейчас это совпадает с именем ветки repo, но сломается при
переименовании.

**Замена:** `git filter-repo`.

## 3. Устаревшая/мёртвая конфигурация ansible.cfg

### 3.1. `transfer_method = scp` (строка 7) и `scp_if_ssh = yes` (строка 6)

- `scp_if_ssh` — **мёртвая опция**: в установленном ansible-core 2.21.3 отсутствует
  (ни в исходниках, ни в config-схеме); реликт старых версий ansible, молча игнорируется.
- `transfer_method = scp` — опция действующая, но сам ansible-core документирует значение `scp`
  так: «Deprecated in OpenSSH. For OpenSSH >=9.0 you must add an additional option to enable
  scp `scp_extra_args="-O"`» (`plugins/connection/ssh.py`, опция `ssh_transfer_method`,
  ini-ключ `transfer_method` секции `[ssh_connection]`). Значение по умолчанию — `smart`
  (sftp > scp > piped). На таргетах с OpenSSH ≥ 9.0 принудительный scp без `-O` может не работать.

**Рекомендация:** удалить обе строки — оставить дефолты (`transfer_method=smart`, sftp как
наиболее надёжный транспорт).

## 4. Мёртвые ссылки и осиротевший код

### 4.1. `deploy-3dprint.yaml:2` — `hosts: pi-camera-3dp`

Хоста/группы `pi-camera-3dp` в inventory нет. `--syntax-check` предупреждает:
`Could not match supplied host pattern, ignoring: pi-camera-3dp` — плейбук сейчас
неисполним. При этом `host_vars/pi-camera-3dp/` (cameras, main, network, users) на месте.
Роли, единственные потребители этого плейбука: `neolink`, `onvif_srvd`, `v4l2rtspserver`,
`videostreamer`, `octoprint` (а `klipper` — его единственная ссылка в
`deploy-3dprint.yaml:30` закомментирована). Природа: спящая подсистема (3D-печать/IP-камеры) —
оборудование может вернуться; решение об удалении за оператором.

### 4.2. `deploy-gameservers.yaml:2` — `hosts: wpc`

`wpc` закомментирован в inventory (`#wpc`: строки 18, 41, 48, 58, 169). `--syntax-check`
предупреждает: `Could not match supplied host pattern, ignoring: wpc`. На месте
`host_vars/wpc/` и `templates/wpc/`. Роли `factorio` и `minecraft` живы через
`deploy-gate.yaml:46-47`; сам плейбук мёртв. Та же природа, что и 4.1.

### 4.3. Корневые `handlers/` — `handlers/motd.yaml`, `handlers/motd-worker.yaml` + `templates/default/`

Ни один плейбук/роль их не упоминает. `handlers/motd.yaml` включает `handlers/motd-worker.yaml`,
который рендерит `templates/default/etc/motd.gentoo.j2` и `templates/default/etc/banner.j2` —
единственные потребители `templates/default/`. Осиротевший кластер (даты каталогов — 2019 год):
мёртвые handlers + мёртвые шаблоны. Корень `handlers/` вообще не является конвенцией ansible —
handlers определяются в плейбуках или ролях.

### 4.4. `group_vars/devices.yaml` — переменная `devices_to_internet`

Группа `[devices]` закомментирована в inventory (`inventory.ini:261`: `; [devices]`), а переменная
`devices_to_internet` больше нигде не используется (проверено grep по всем yaml/j2).
Осиротевший group_vars.

### 4.5. Роли-сироты (нет ссылок из плейбуков и из других ролей)

`boinc`, `clamav`, `keepass`, `letsencrypt`, `openwebrx`, `smartctl`, `klipper`
(единственная ссылка закомментирована — см. 4.1). Примечания:
- `clamav` упомянут в `README.md` (TODO) как будущая работа — возможно, осознанный резерв;
- `smartctl` не путать с `smartctl_exporter` (последний жив: gate/servers/workstations);
- `fail2ban` — сирота снята: роль оживлена change'ом `gate-defense-hardening`
  (подключена в `deploy-gate.yaml`, разворачивает конфиги с гейта);
- остальные — требует решения оператора: мёртвый код или осознанный резерв.

### 4.6. Спящие `host_vars/` (хосты закомментированы или отсутствуют в inventory)

`host_vars/wpc/`, `host_vars/pi-camera-3dp/`, `host_vars/sdr/` (`; sdr` — `inventory.ini:30, 60, 184`).
Та же природа, что и 4.1–4.2: спящие подсистемы, не мёртвый код в узком смысле.

## 5. Мёртвая (игнорируемая) переменная

### 5.1. `group_vars/workstations_windows.yaml:6` — `ansible_ssh_port: 5985`

Соединение — `ansible_connection: winrm` (строка 4). Winrm-плагин ansible-core читает порт
только из `ansible_port` / `ansible_winrm_port` (`plugins/connection/winrm.py`, DOCUMENTATION
опции `port`); `ansible_ssh_port` им **игнорируется** — реликт ssh-эры. Дефолт плагина — порт
5986 (https); если целевой порт 5985 (http), корректные переменные — `ansible_port: 5985` +
`ansible_winrm_scheme: http`. Сейчас переменная — мёртвая конфигурация: фактическое подключение
идёт на дефолтный порт плагина, а не на указанный 5985.

## 6. Конфликты с каноном проекта (нужно решение оператора)

### 6.1. `portage-update.yaml` — плейбук целиком

- строка 7: `portage: sync: yes` (модуль `community.general.portage` → `emerge --sync`) —
  мутирует дерево portage. Spec `system/portage`: «Ansible — read-only проверка состояния
  пакетов», portage-домен (конфиг/деревья) ведёт mcp-gentoo; spec `system/package-manifest`:
  «В области манифеста пакетов Ansible SHALL только проверять состояние пакетов».
- строка 11: `shell: layman -fS` — см. 2.1 (инструмент EOL + конфликт с собственным манифестом
  `roles/portage/defaults/main.yaml:12`).

Плейбук никем не упоминается (ни документацией, ни другими плейбуками); вероятно, реликт до
LLM-миграции. **Рекомендация:** признать устаревшим (удалить) либо передать синхронизацию
дерева в зону MCP.

### 6.2. `roles/packages` — `win_chocolatey` с `state: latest`

`roles/packages/tasks/windows.yaml:3,11` устанавливает/обновляет Windows-пакеты через
`chocolatey.chocolatey.win_chocolatey` с `state: latest` (неидемпотентно: апгрейд на каждом
прогоне). Spec `system/package-manifest`: «Ansible — детектор состояния пакетов, не установщик…
в репозитории SHALL NOT оставаться задач установки/удаления пакетов», сценарий «Мёртвый
установщик удалён»: «ни один playbook/роль не вызывает модуль установки пакетов». Формально
область требования — gentoo-манифест (portage), и Windows/chocolatey — серая зона.
**Нужно решение оператора:** распространять ли принцип «Ansible = детектор» на Windows-домен.

### 6.3. EOL-софт в `roles/packages/defaults/main.yaml` (список `windows_packages.wide`)

- `silverlight` (строка 20) — Microsoft Silverlight: поддержка завершена 12.10.2021 (EOL);
- `classic-shell` (строка 22) — Classic Shell: развитие прекращено (~2018), преемник — Open-Shell;
- `jre8` (строка 12) — Oracle JRE 8: устарел (под вопросом — проверить актуальность).

**Статус:** проверить необходимость на хостах; решение за оператором.

## 7. Сопутствующие наблюдения (не устаревание в узком смысле, но рядом)

- `clean-prometheus-metrics.yaml:11` — `vars_prompt` с именем `timeout`: ansible выдаёт
  `[WARNING]: Found variable using reserved name 'timeout'` (зарезервированное имя).
  Переименовать (например, `wait_timeout`).
- `deploy-nexus7-devices.yaml:24` — `apt: state: latest` (неидемпотентно); списки пакетов
  захардкожены inline в задачах (`vars: packages:` — строки 26–30, 38–40) вместо defaults/vars
  ролей (манифест `system/package-manifest` на Debian-хосты не распространяется, но конвенция
  «списки — в переменных» уместна).
- `deploy-iot.yaml:2-3` — пустой play `hosts: gate, gather_facts: yes` без задач/ролей: только
  собирает факты о gate, которые в плейбуке ничем не используются. Вероятно, реликт.
- `test.yaml:13` — `debug: msg="got it"` — легаси-синтаксис key=value; сам файл — черновой
  play по `spc` (кандидат на удаление как scratch).
- `roles/zsh/tasks/main.yaml:23-26` — `copy: src: ~/.oh-my-zsh/templates/zshrc.zsh-template`
  без `remote_src: yes`: src ищется на контроллере (там отсутствует). Задача почти сломана,
  но маскируется условием `when: not item.stat.exists` (на развёрнутых хостах `.zshrc` уже
  есть → задача пропускается). Проверить и добавить `remote_src: yes` либо удалить.
- `library/portage_state.py:1,4,6` — python2-реликвии: shebang `#!/usr/bin/python`,
  `from __future__ import absolute_import, division, print_function`, `__metaclass__ = type`
  (no-op'ы в python3; на хостах без `/usr/bin/python` shebang нерелевантен, т.к. модуль
  выполняется интерпретатором ansible).
- `lookup_plugins/nft.py:8`, `lookup_plugins/ship.py:9` — легаси-паттерн `from __main__ import
  display`; `lookup_plugins/ship.py:19` читает `vars/network.yaml` при импорте по CWD-относительному
  пути (хрупко при запуске ansible из другого каталога) и выполняет парсинг на уровне модуля
  (побочный эффект при импорте).
- Смешанный стиль ссылок на модули: часть ролей использует FQCN (`ansible.builtin.*` —
  hyprland, mcp-gentoo, flameshot, kitty, wayland), большинство — bare-имена. Bare-имена
  коллекционных модулей (`htpasswd`, `ini_file` → community.general; `sysctl`, `synchronize` →
  ansible.posix; `routeros_command` → community.routeros; `win_*` → ansible.windows /
  chocolatey.chocolatey; `portage` → community.general) разрешаются в текущем окружении, но
  зависят от установленных коллекций; FQCN надёжнее и лучше самодокументируется.

## 8. Перекрёстные ссылки

| Находка здесь | В `DEPRECATION.md` |
|---|---|
| 1.1 `roles/mosquitto` (apt_key, apt_repository) | записи 1–2 (дублируют) |
| 1.1 `roles/homed` (apt_key, apt_repository) | записи 3–4 (дублируют) |
| 1.1 `roles/telegraf` Debian/Ubuntu | **не зарегистрировано** (динамический include — syntax-check не ловит) |

Починка записей `DEPRECATION.md` выполняется отдельными change'ами (см. шапку того файла).
Этот файл — источник записей для change'ов по итогам статического аудита.

---

*Создано по итогам аудита кода (openspec explore, 2026-12-22). Область: весь репозиторий
кроме `legacy/` и `openspec/`. Изменения состояния хостов не выполнялись; использованы только
read-only операции (разбор файлов, `--syntax-check`, grep).*