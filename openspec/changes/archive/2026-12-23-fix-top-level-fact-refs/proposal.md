# Proposal

## Why

`DEPRECATION.md` содержит две записи с предупреждением `INJECT_FACTS_AS_VARS default to True is deprecated`
(источники: `roles/nginx/tasks/simple_proxy.yaml:14` и `roles/bind/templates/etc/bind/pri/domain.local.zone.j2`).
Механизм (ansible-core 2.21.3, control node): при дефолте `INJECT_FACTS_AS_VARS=True` каждый top-level fact
помечается deprecation-тегом (`ansible/vars/manager.py`), предупреждение срабатывает на **обращение** к top-level
fact-переменной (`ansible_distribution`, `ansible_date_time`, …); namespaced `ansible_facts` тегом не помечается.
Фича удаляется в ansible-core 2.24 — после этого все такие ссылки станут undefined.

Реестр зафиксировал только 2 места, потому что остальные роли с 21.12 не прогонялись. Полный grep по активным
файлам нашёл ~35 активных ссылок того же класса в 25 файлах. Чинить только записи реестра — значит получить
ещё ~15 записей при прогонах остальных ролей и массовый слом в 2.24; чиним всё одним change'ом.

## What Changes

- Замена ссылок на top-level факты на namespaced-доступ `ansible_facts['<fact>']` (официальная подсказка самого
  ansible: `help_text='Use ansible_facts["fact_name"] (no ansible_ prefix) instead'`) во всех активных местах:
  - `include_tasks: "{{ ansible_distribution }}/packages.yaml"` (и аналогично `configure.yaml` у ntp) — 14 ролей:
    nginx, sshd, zsh, htop, ntp, telegraf, node_exporter, logrotate, wayland, hyprland, kitty, ly, pipewire, flameshot;
  - `roles/nginx/` — `tasks/main.yaml`, `tasks/simple_proxy.yaml` (запись реестра №1, fallback `default(ansible_distribution)`),
    `tasks/simple_site.yaml`, `tasks/status.yaml`, `templates/etc/nginx/nginx.conf.j2`;
  - `roles/node_exporter/tasks/main.yaml` — 6 ссылок;
  - `roles/bind/templates/etc/bind/pri/domain.local.zone.j2` (запись реестра №2) и `domain.external.zone.j2`;
  - `templates/default/etc/banner.j2` — `ansible_date_time`, `ansible_env`;
  - `play.yaml`, `roles/packages/tasks/main.yaml` — `ansible_os_family`;
  - `roles/windows_tune/tasks/main.yaml` — `ansible_memtotal_mb`;
  - `roles/telegraf/tasks/{Ubuntu,Debian}/packages.yaml` — `ansible_lsb.codename`.
- `DEPRECATION.md`: записи 1–2 переводятся в пометку «починено change'ом `fix-top-level-fact-refs`»
  (по образцу записи про `from_yaml` / `firewall-drop-from-yaml`).
- Поведение рендеринга не меняется: `ansible_facts['X']` даёт то же значение, что и `ansible_X`;
  доступ через `hostvars[h].ansible_facts.*` и `ansible_check_mode`/`ansible_role_name`/connection-vars
  (`ansible_user`, `ansible_connection`, …) не затронуты — это не факты.
- Не трогаем: `legacy/roles/*` (7 файлов — неактивный архив, правка при возврате роли), закомментированный код
  (`roles/minecraft/defaults/main.yaml`), `group_vars/workstations_windows.yaml` (`ansible_ssh_port` — var, не факт).
- Ограничение оператора: выкатка в прод не требуется и не выполняется — верификация только `--check --diff`
  (read-only к хостам). Рендер после правок идентичен, состояние хостов не меняется.

## Capabilities

### New Capabilities

- Нет.

### Modified Capabilities

- Нет. Поведение ролей (какие пакеты ставятся, какой конфиг рендерится, условия `when`) не меняется —
  правка затрагивает только способ доступа к значениям фактов. Чистый рефакторинг →
  в `.openspec.yaml` ставится `skip_specs: true`.

## Impact

- Код: 25 активных файлов (список в What Changes) + `DEPRECATION.md`.
- Хосты: мутаций нет; верификация — только `--check --diff` прогоны по затронутым тегам/ролям.
  Apply/выкатка — отдельный шаг с явным разрешением оператора (не требуется для корректности).
- Зависимости: контроль-нода ansible-core 2.21.3 (предупреждение воспроизводится здесь);
  удаление фичи — ansible-core 2.24.
- Открывает путь к последующему опциональному change'у: явный `INJECT_FACTS_AS_VARS = false` в `ansible.cfg`
  (сейчас невозможен — сломает оставшиеся ссылки).