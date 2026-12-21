# Tasks

Правило периода: любые прогоны по хостам — только `--check`/read-only (`--syntax-check`,
`ansible-inventory`, ad-hoc debug, дампы и рендер-пробы через delegate_to localhost).
Порядок фаз и протокол сверки — design.md D1/D2; паттерны замены — D2 (P1–P5).

## 1. Pre-flight: golden-снимки и рендер-пробы

- [x] 1.1 Расширить `dump-merged-vars.yaml`: добавить хостов ai, sdr, eee-linux,
  elena-notebook, ip-camera-cube, pi-camera-3dp (покрыть все слояжные паттерны);
  дополнить плейбук вторым файлом `native-vars-{{ out_prefix }}-{{ inventory_hostname }}.json`
  со списком целевых нативных переменных хоста (состав — по матрице консёрнов design D8,
  пополняется по фазам). Verify: `ansible-playbook dump-merged-vars.yaml -e out_prefix=before`
  отрабатывает зелёным на всех 10 хостах (delegate_to localhost, состояние хостов не меняет).
- [x] 1.2 Снять before-снимки: merged_vars-дерево + нативные переменные для всех хостов
  дампа. Verify: в `/tmp/opencode/` лежат `*-before-*.json` по каждому хосту; все файлы
  парсятся `python3 -c "import json; json.load(open(...))"`.
- [x] 1.3 Рендер-пробы before (baseline): read-only плейбук рендерит на gate
  `nftables.rules.j2` и observer `config.yaml.j2` (template + delegate_to localhost;
  lookup-плагины `nft`/`ship` контроллер-сайдовые — должны сработать). Verify:
  отрендеренные файлы сохранены как before-baseline для фаз (c)/(d); если какой-то
  lookup не резолвится без подключения к хосту — зафиксировать ограничение в задаче-отчёте
  и для этого шаблона покрыть проверку `--check` + ручным diff рендера.

## 2. Фаза (a): механический снос (P1) + мёртвый код (P5)

- [x] 2.1 Self-check'и `merged_vars[ansible_role_name]` → прямое чтение своей переменной
  (wayland, pipewire, ly, kitty, flameshot, hyprland — `tasks/check.yaml`, `load_theme.yaml`);
  комментарий «ключ merged_vars совпадает с именем роли» удалить.
  Verify: `grep -rn "merged_vars\[" roles/` пуст;
  `ansible-playbook deploy-linux-workstations.yaml --check --limit spc` доходит до задач
  проверки бинарников (pass или drift-отчёт — корректно).
- [x] 2.2 P1 батч «экспортеры/мониторинг»: mikrotik_exporter, smartctl_exporter,
  nftables_exporter, wmi_exporter, prometheus (`monitoring`), telegraf — `merged_vars.X` → `X`.
  Verify: `grep -rn "merged_vars\.\(mikrotik_exporter\|smartctl_exporter\|nftables_exporter\|wmi_exporter\|monitoring\|telegraf\)" roles/` пуст;
  дамп-diff: нативные значения == before-дерево.
- [x] 2.3 P1 батч «сервисы»: bind, nginx (+`opencode_proxy`-потребители), grafana
  (включая `templates/etc/grafana/qwe`), journald, locale, logrotate, 3proxy
  (`three_proxy`), ntpd-потребитель ntp — ЧАСТИЧНО: только те ссылки, что не требуют
  повышения (ntp читает `ntpd` — это фаза (b), здесь не трогать).
  Verify: grep по ключам батча пуст; дамп-diff идентичен before.
- [x] 2.4 P1 батч «приложения»: minecraft, factorio, klipper, octoprint, wiki —
  `merged_vars.X` → `X` во всех tasks/templates (включая `.j2` с нестандартными телами).
  Verify: grep пуст; `--syntax-check` затронутых плейбуков; дамп-diff идентичен before.
- [x] 2.5 Кросс-хост паттерн: cameras_site, fail2ban, video_processing, neolink —
  `hostvars[h].merged_vars` → `hostvars[h]`; `'stream_paths' in hostvars[h].merged_vars`
  → `'stream_paths' in hostvars[h]`; `v_camera: "{{ hostvars[h].merged_vars }}"` →
  `hostvars[h]`. Verify: `grep -rn "merged_vars" roles/cameras_site roles/fail2ban
  roles/video_processing roles/video roles/neolink` пуст;
  `--check --limit gate --tags cameras_site` (или тег роли video_processing в
  deploy-gate/deploy-linux-workstations) проходит.
- [x] 2.6 Мёртвый код (P5): удалить блок `router_paths` из
  `roles/firewall/templates/etc/nftables/nftables.rules.j2` (Jinja-комментарий ~378–386);
  удалить proxy-блок (строки 2–5, 9–17: `proxy3_secrets`, `three_proxy.ports.socks`,
  `external_interfaces_kis`) из `roles/observer/templates/etc/observer/config.yaml.j2`;
  удалить мёртвую копию `dist_difference` из `roles/node_exporter/defaults/main.yaml`
  (предварительно убедиться: `grep -rn "dist_difference" roles/node_exporter/` — только
  объявление). Verify: `grep -rn "router_paths\|proxy3_secrets" roles/` пуст;
  рендер-проба observer после удаления = before-baseline байт-в-байт (комментарии не
  рендерятся).
- [x] 2.7 Gate фазы (a): дамп-diff по всем 10 хостам (нативные == before-дерево по
  затронутым консёрнам), `python3 -m unittest discover -s tests -v` зелёный,
  `grep -rn "merged_vars" roles/ *.yaml | wc -l` заметно ниже 577. Коммит фазы.

## 3. Фаза (b): повышения в group_vars/all (P2) + сплит windows (P4)

Каждое повышение в том же коммите включает полные host-деревья для существующих partial
оверрайдоров (иначе нативное замещение сломает хосты между коммитами — design D7).

- [x] 3.1 `tor`: дерево из `roles/tor/defaults/main.yaml` → `group_vars/all/tor.yaml`
  (роль сохраняет `packages`-манифест). Потребители (3proxy, bind, firewall, tor) читают
  `tor.*` нативно. Verify: `ansible gate -m debug -a "var=tor"` показывает дерево;
  дамп-diff: `tor` в before-дереве == нативная переменная.
- [x] 3.2 `ntpd`: дерево → `group_vars/all/ntpd.yaml`; потребитель ntp
  (`templates/etc/systemd/timesyncd.conf.j2`) — префикс снят. Verify: аналогично 3.1
  для `ntpd`; `--check --limit gate --tags ntp` (или где роль ntp) проходит.
- [x] 3.3 `xorg`: дерево → `group_vars/all/xorg.yaml`; partial-оверрайдоры spc/eee-linux/wpc
  → полные деревья (defaults + monitors/options/videocards); потребители: роль xorg
  (templates, включая `xrandrapply.j2.sh`) и awesome (`theme.j2.lua`,
  `defines-global.j2.lua` — fonts/icons/options/videocards).
  Verify: дамп-diff для spc/eee-linux/wpc: `xorg` native == before-дерево;
  рендер-проба `theme.j2.lua`/`xrandrapply.j2.sh` на spc = before-baseline.
- [x] 3.4 `hyprland`: дерево → `group_vars/all/hyprland.yaml` (темы в
  `roles/hyprland/defaults/themes/` НЕ двигаются; `theme_dir: "{{ playbook_dir }}/..."`
  резолвится в group_vars — проверить!); spc-оверрайд (theme, primary_monitor) → полное
  дерево; потребители: роль hyprland (все templates), flameshot/kitty (`load_theme.yaml`),
  wayland. Verify: дамп-diff spc: `hyprland` native == before-дерево;
  `--check --limit spc` с тегами hyprland/flameshot/kitty доходит до задач без ошибок
  переменных; рендер-проба `hyprland.lua`/`monitors.lua` на spc = before.
- [x] 3.5 `windows` (D5): сплит `windows_packages` (defaults роли packages),
  `windows_oem` (defaults роли windows_oem), `windows_tune` (defaults роли windows_tune);
  `host_vars/elena-notebook.yaml`: `windows.oem` → полное `windows_oem`, `windows.users`
  → `windows_users`; потребители: packages (`tasks/windows.yaml`), windows_oem,
  windows_tune. Verify: `grep -rn "merged_vars.windows" roles/` пуст;
  `ansible-playbook deploy-windows-hosts.yaml --syntax-check`; дамп-diff
  elena-notebook: `windows_*` == before-поддеревья; тест 3.6 зелёный.
- [x] 3.6 Тест структурных инвариантов `tests/test_vars_layout.py` (часть 1):
  повышенные деревья существуют в `group_vars/all/<concern>.yaml` и ОТСУТСТВУЮТ в
  defaults соответствующих ролей (кроме `packages`); `windows_packages/windows_oem/
  windows_tune` объявлены ровно по одному разу (роль или elena-notebook-хост).
  Verify: `python3 -m unittest tests.test_vars_layout -v` зелёный.
- [x] 3.7 Gate фазы (b): дамп-diff всех хостов, unittest полный зелёный, коммит фазы.

## 4. Фаза (c): расплющивание (P3) + снос portage (D6)

- [ ] 4.1 `ly`: `host_vars/spc/ly.yaml` → полное дерево (defaults роли + box_title).
  Verify: дамп-diff spc: `ly` native == before-дерево; `--check --limit spc --tags ly`.
- [ ] 4.2 `wayland`: `host_vars/spc/wayland.yaml` → полное дерево (defaults + monitors +
  wallpapers_dir + portal); cross-role чтение `wayland.monitors` ролью hyprland
  (monitors.lua) нативно работает с host_vars. Verify: дамп-diff spc; рендер-проба
  `monitors.lua` = before.
- [ ] 4.3 `pipewire`: `host_vars/spc/pipewire.yaml` → полное дерево (defaults dgx/
  required_* + default_nodes/disabled_devices/priority_devices). Verify: дамп-diff spc;
  рендер-пробы `99-xonar-dgx.conf`, `10-default-nodes.lua` = before.
- [ ] 4.4 `grub2`: полные деревья в host_vars ai/eee-linux/gate/spc/wpc (defaults +
  хостовые оверрайды). Verify: дамп-diff 5 хостов: `grub2` native == before;
  рендер-проба `grub.j2` на gate = before.
- [ ] 4.5 `node_exporter`: полные деревья в host_vars ai/eee-linux/gate/pi-camera-3dp/
  spc/wpc; `textfile-script-runner.j2.sh` читает `node_exporter.textfile_dir` нативно.
  Verify: дамп-diff 6 хостов; рендер-проба скрипта = before.
- [ ] 4.6 `hardware`: полные деревья в host_vars ×6 (sdr/eee-linux получают `storage`
  из defaults роли smartctl_exporter — native-замещение не должно потерять фолбэк);
  в роли video — `hardware.video | default([])` в when-условиях.
  Verify: дамп-diff 6 хостов; `grep -n "hardware.video" roles/video/tasks/main.yaml`
  содержит default-фильтр; `--check` роли video на хосте без hardware не падает.
- [ ] 4.7 `journald`: аудит объявлений (role defaults; вложенное `journald:` в
  `group_vars/all/all.yaml` — не относится к консёрну, не трогать), снятие префикса у потребителя.
  Verify: grep `merged_vars.journald` пуст; дамп-diff gate.
- [ ] 4.8 Снос portage (D6): удалить из роли portage tasks «флаги cpu», prepare_portage
  (файл), make.conf template, package.license copy, include make_ansible_repository
  (файл) + templates repos.conf/repo_name; удалить `install_ebuild.yaml` и include'ы в
  mikrotik_exporter/smartctl_exporter/nftables_exporter; сохранить check_packages +
  logrotate-import; удалить осиротевшие объявления `portage:` — блок из role defaults
  (`packages` сохранить), файлы `group_vars/workstations_linux/portage.yaml` и
  `host_vars/{ai,eee-linux,gate,sdr,spc,wpc}/portage.yaml` (единственный ключ — удалить
  файлы целиком). Verify: `grep -rn "merged_vars.portage\|install_ebuild" roles/` пуст;
  `ansible-playbook deploy-gate.yaml --check --limit gate --tags portage` доходит до
  задачи check_packages и НЕ содержит template-задач; `--syntax-check` всех deploy-
  плейбуков; дамп-diff: `portage` в before-дереве не имеет нативных потребителей
  (рендер удалён — значение никуда не мигрирует).
- [ ] 4.9 Тест структурных инвариантов (часть 2): flattened-деревья хостов
  (ly/wayland/pipewire/grub2/node_exporter/hardware) являются СЛОВАРЯМИ и содержат
  ключи, необходимые потребителям (per-concern: required_binaries/required_paths для
  self-check-ролей; textfile_dir; storage для hardware). Verify:
  `python3 -m unittest tests.test_vars_layout -v` зелёный.
- [ ] 4.10 Gate фазы (c): дамп-diff всех хостов, unittest, коммит фазы.

## 5. Фаза (d): firewall (D3) + observer (D4)

- [ ] 5.1 Firewall-группы: в 18 group-файлах `firewall: {<group>_to_internet: ...}` →
  top-level `<group>_to_internet: ...` (имена сохраняются; host-файлы `firewall:
  {host_to_internet|to_host}` НЕ трогать). Verify: `ansible-inventory --host <представитель
  каждой из 3 групп>` содержит новый top-level ключ; скрипт-сверка: для каждого хоста
  объединение `<group>_to_internet` его групп == before-дерево `firewall` minus
  host-ключи.
- [ ] 5.2 nftables.rules.j2: group-секции читают `hostvars[group_hosts|first][group_varname]`
  (вместо `.merged_vars.firewall[...]`), проверка `'firewall' in host` →
  `group_varname in host`; to_host-секция — `firewall.to_host` (нативно на gate/sdr).
  Verify: рендер-проба на gate = before-baseline с единственными отличиями: отсутствие
  мёртвого router_paths-комментария (не рендерится) — т.е. ОТРЕНДЕРЕННЫЙ вывод байт-в-байт
  равен before; `--check --limit gate --tags firewall`.
- [ ] 5.3 Observer-фрагменты: `observer_journald` (11 записей) в `group_vars/all/all.yaml`,
  `observer_logfile` (5) в `group_vars/gentoo.yaml`, `observer_journald_extra` (4) +
  `observer_grafana` в `host_vars/gate/observer.yaml` (заменить `observer.entryes.*`);
  `config.yaml.j2`: journald-цикл = `observer_journald_extra | default([]) +
  observer_journald` (host-first), logfile = `observer_logfile | default([])`,
  grafana = `{% if observer_grafana is defined %}`. Verify: рендер-проба на gate =
  before-baseline (состав и порядок записей совпадают); `--check --limit gate --tags observer`.
- [ ] 5.4 Тест структурных инвариантов (часть 3): имена `<group>_to_internet` уникальны
  среди всех group_vars (никаких коллизий top-level); observer-фрагменты не пересекаются
  с group/host-ключами других консёрнов; в group_vars больше нет top-level ключей
  `firewall`/`observer` (кроме host_vars — там single-source допустим). Verify:
  `python3 -m unittest tests.test_vars_layout -v` зелёный.
- [ ] 5.5 Gate фазы (d): дамп-diff, unittest, коммит фазы.

## 6. Финал: удаление плагина

- [ ] 6.1 Финальное golden-сравнение (последнее с плагином): прогон дампа, отчёт
  «нативные переменные == before-дерево» по ВСЕМ консёрнам матрицы D8 для всех 10 хостов.
  Verify: отчёт без расхождений (нулевой diff по значениям).
- [ ] 6.2 Ноль потребителей: `grep -rn "merged_vars" roles/ *.yaml tests/ vars/
  vars_plugins/ dump-merged-vars.yaml` — единственные оставшиеся упоминания: тесты
  плагина и сам плагин (удаляются в 6.3). Verify: вывод grep содержит только
  `vars_plugins/merged_vars.py`, `tests/test_merged_vars.py`, `dump-merged-vars.yaml`.
- [ ] 6.3 Удалить: `vars_plugins/merged_vars.py` (+`__pycache__`), `tests/test_merged_vars.py`,
  `plugins/vars/` (`.pyc`-артефакты 2020 + `__pycache__`), `dump-merged-vars.yaml`.
  Verify: путей не существует; `python3 -m unittest discover -s tests -v` зелёный
  (остались test_package_manifest, test_portage_state, test_secret_policy,
  test_vars_layout); `ansible-playbook play.yaml --syntax-check` и `--check --limit gate`
  проходят без vars-плагина.
- [ ] 6.4 Проверка секретов: `python3 -m tests.test_secret_policy` зелёный; новых открытых секретов
  в повышенных/flattened-файлах нет (ленивые vault-ссылки — ссылки). Verify: тест зелёный;
  `grep -rn "_secrets\." group_vars/all/ | grep -v "{{"` пуст (только jinja-ссылки).
- [ ] 6.5 TODO.md: отметить шаг #4 `merged-vars-removal` выполненным; в «Открытые вопросы»
  оставить только живые (bootstrap gentoo-хоста, list-merge-наследие закрыто этой фазой).
  Verify: diff TODO.md соответствует.

## Workflow follow-up

- `openspec validate merged-vars-removal` — до archive.
- Archive через `openspec-archive-change`: синк дельт (REMOVED всех 6 требований
  `inventory/merged-vars`; MODIFIED в workstation/{flameshot,kitty,hyprland,ly,pipewire}).
- После архивации: `openspec list --specs` — `inventory/merged-vars` снят, остальные
  capability на месте; `openspec show "workstation/pipewire" --type spec` — новые
  формулировки источников.