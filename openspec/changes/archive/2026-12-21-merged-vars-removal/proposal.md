# Proposal

## Why

Шаг #4 плана LLM-миграции (TODO.md). Var-плагин `merged_vars` строит «второй инвентарь»
переменных: сливает defaults всех ролей, group_vars и host_vars с собственным приоритетом,
deep-merge словарей, list-merge по `name/mac/ifname` и кешем — всё это скрыто от нативных
механизмов Ansible. Это затрудняет чтение репозитория (в том числе LLM, который теперь
управляет инфраструктурой), порождает класс мёртвых ссылок (`merged_vars.router_paths`,
`merged_vars.proxy3_secrets` — обе внутри Jinja-комментариев) и блокирует шаг #5
(`llm-workflow`). Шаги #1–#3 завершены, консёрн portage-пакетов мигрирован; остаток —
577 вхождений в 125 файлах живого кода/шаблонов, ~37 консёрнов.

## What Changes

Инкрементальный снос по консёрнам; фазы соответствуют декомпозиции TODO #4 (a–d) и финалу.

- **Фаза (a) — механическая** (однослойные объявления): `merged_vars.X` → `X`
  (minecraft, factorio, telegraf, klipper, octoprint, wiki, locale, logrotate, bind, nginx,
  exporters, three_proxy и др.); `monitoring` уже нативно видим (group_vars/all);
  `network`/`hard_disks` — нативные host-переменные; self-check'и
  `merged_vars[ansible_role_name]` → ролевые переменные; кросс-хост-чтения
  `hostvars[h].merged_vars` → `hostvars[h]` (cameras_site, fail2ban, video_processing,
  neolink). Удаление мёртвых блоков: `router_paths` в nftables.rules.j2, proxy-блок
  (включая `proxy3_secrets`/`three_proxy`) в config.yaml.j2 observer.
- **Фаза (b) — повышение в group_vars/all** (кросс-ролевые чтения defaults чужих ролей,
  деревья целиком): `tor` (читают 3proxy, bind, firewall), `xorg` (читает awesome),
  `hyprland` (читают flameshot, kitty, wayland), `ntpd` (читает ntp).
  `windows` сплитуется в per-role непересекающиеся переменные
  (`windows_packages`/`windows_oem`/`windows_tune`) — повышение не нужно, каждая роль
  читает своё дерево; `hardware` и `monitoring` повышения не требуют (значения hardware
  уже в host_vars, monitoring уже в group_vars/all); дедупликация `dist_difference`
  (копия в node_exporter — мёртвая).
- **Фаза (c) — расплющивание (полные структуры)** (partial-оверрайды host_vars поверх
  defaults): `hyprland`, `ly`, `wayland`, `pipewire`, `xorg`, `grub2`, `node_exporter`,
  `journald`, `hardware`; **portage** — снос рендера и установочных механизмов из роли
  (make.conf, repos.conf, package.license, prepare_portage, make_ansible_repository,
  install_ebuild + правка трёх exporter-ролей, включаящих install_ebuild; spec
  `system/portage` уже гласит «portage-конфиг ведёт MCP; repo = манифест;
  Ansible = read-only проверка») и удаление осиротевших объявлений `portage:` во всех
  трёх слоях (role defaults, group_vars/workstations_linux, host_vars ×6 — файлы
  удаляются целиком).
- **Фаза (d) — мультислойный list-merge**: `firewall` (18 group_vars + 19 host_vars,
  слияние между группами хоста) и `observer.entryes` (all + gentoo + host_vars,
  слияние списков по `name`) — итоговая схема по решению design.md (исследование
  пересечений, варианты, рекомендация).
- **Финал**: удаление `vars_plugins/merged_vars.py`, `tests/test_merged_vars.py`
  (32 теста), устаревших артефактов `plugins/vars/*.pyc` (2020); retirement spec
  `inventory/merged-vars`; расширение покрытия `dump-merged-vars.yaml` (сейчас 4 хоста —
  добавить представителей каждого слояжного паттерна), golden-сравнение effective-значений
  до/после каждой фазы; после финала `dump-merged-vars.yaml` удаляется вместе с плагином
  (дамп опирается на саму переменную `merged_vars`).
- Union-шум `merged_vars.packages` (39 ролей, нулевых потребителей — принятый шум шага #2)
  исчезает вместе с плагином, миграции не требует.
- **BREAKING** — интерфейс `merged_vars` перестаёт существовать. Состояние хостов не
  затрагивается (жёсткое правило периода переделки: только `--check`).

## Capabilities

### New Capabilities

- нет.

### Modified Capabilities

- `inventory/merged-vars`: retirement capability — снимаются все 6 требований
  (плагин удаляется, дерево `merged_vars` не существует).
- `workstation/flameshot`: источник бинарника проверки — нативная ролевая переменная
  `flameshot.required_binaries` вместо `merged_vars.flameshot.required_binaries`
  (поведение проверки не меняется).
- `workstation/kitty`: аналогично — `kitty.required_binaries`.
- `workstation/hyprland`: источник monitors.lua — `wayland.monitors` (нативная
  host-переменная) вместо `merged_vars.wayland.monitors`; источник workspaces —
  без префикса `merged_vars`.
- `workstation/ly`: параметры `/etc/ly/config.ini` — переменная `ly` вместо
  `merged_vars.ly` (значения spc-эталона сохраняются).
- `workstation/pipewire`: источники `alsa.conf.d`/`main.lua.d` — `pipewire.alsa_conf`/
  `pipewire.wireplumber` вместо `merged_vars.pipewire.*`.

Спеки `gate/*`, `system/*`, `secrets/*` упоминаний `merged_vars` не содержат —
изменения firewall/portage для них implementation-only.

## Impact

- **Код**: ~44 роли (tasks/templates/defaults), `group_vars/` (повышения, расплющивание),
  `host_vars/` (полные структуры вместо partial-оверрайдоров); удаление
  `vars_plugins/merged_vars.py`, `tests/test_merged_vars.py`, `plugins/vars/` (.pyc-остатки),
  `dump-merged-vars.yaml` (расширение покрытия → удаление на финале).
- **Хосты**: во время change'а — НИЧЕГО (check-only период); сам change состояния хостов
  не меняет — новая семантика переменных вступит в силу при следующих деплоях.
- **Секреты**: новых открытых секретов нет; ленивые vault-ссылки (`{{ ..._secrets.* }}`,
  `{{ telegram.* }}`) мигрируют как ссылки, не значения; `homed_zigbee_key` — вне скоупа
  (заметка в TODO.md).
- **Проверка**: `python3 -m unittest discover -s tests`; `ansible-playbook --syntax-check`
  и `--check --limit <host>` по затронутым плейбукам; `ansible-inventory`; golden-дамп
  effective-значений до/после (ожидаемый diff: дерево `merged_vars` исчезает, значения —
  идентичны в нативных переменных).