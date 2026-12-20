# Design

## Context

Мотивация — в proposal.md. Здесь только состояние, определяющее подход:

- Плагин `vars_plugins/merged_vars.py` даёт потребителям четыре механизма, отсутствующих
  в нативном Ansible: (1) глобальную видимость defaults всех ролей, (2) deep-merge
  partial-оверрайдоров между слоями, (3) list-merge по `name/mac/ifname`, (4) удобное
  кросс-хост-чтение `hostvars[h].merged_vars`.
- Объявления консёрнов уже лежат в нативных слоях (role defaults / group_vars / host_vars);
  нативный приоритет скаляров (host > group > role-default) совпадает с приоритетом плагина.
  Плагин добавляет только перечисленные выше механизмы — снос сводится к их замене или
  сознательному отказу.
- Ключевой факт исследования: **у большинства консёрнов под-ключи не пересекаются между
  источниками**. `firewall`: каждая группа объявляет свой уника `<group>_to_internet`;
  `observer`: имена journald-записей all (11 sshd/systemd-*) и gate (4 dhcpd*) не
  пересекаются; `windows`: три роли объявляют непересекающиеся поддеревья
  (`packages`/`oem`/`{pagefile,tune}`). Т.е. плагин здесь делает не разрешение конфликтов,
  а простое объединение — а объединение непересекающихся ключей воспроизводится
  независимыми top-level переменными без всякого слияния.
- Реальные deep-merge-зависимости существуют только в паттерне «host_vars частичен,
  достраивается defaults роли/группы» (hyprland, ly, wayland, pipewire, xorg, grub2,
  node_exporter, hardware, portage): spc-хосты переопределяют 2 под-ключа из 17
  (hyprland) или 1 из 4 (ly). Нативное замещение целой переменной здесь ломается —
  нужны полные структуры или явный combine.
- Период переделки: хосты не трогаем, только `--check`/read-only. `--check` НЕ рендерит
  шаблоны — ошибки в templates latens (так жила мёртвая ссылка `proxy3_secrets`).
- Инструмент сверки: `dump-merged-vars.yaml` (golden-дамп effective-значений, delegate
  на localhost); покрытие сейчас 4 хоста (gate, spc, cephos-mirzamon, wpc).
- Решения оператора: один change с фазами; portage-рендер сносится сразу; firewall —
  по итогам исследования (этот документ); кросс-ролевые повышения — в `group_vars/all`.

## Goals / Non-Goals

**Goals:**

- Ноль потребителей `merged_vars` в живом коде/шаблонах; плагин, тесты плагина,
  дамп-плейбук и `.pyc`-артефакты удалены; spec `inventory/merged-vars` снят.
- Эквивалентность effective-значений: что плагин отдавал — то читают нативные переменные
  (проверяется дампами до/после каждой фазы + render-пробами шаблонов).
- Снос portage-рендера из роли `portage` (код приводит себя в соответствие уже
  переписанному spec `system/portage`: конфиг ведёт MCP, Ansible — read-only проверка).
- Удаление мёртвого кода (ссылки в Jinja-комментариях) вместо миграции.

**Non-Goals:**

- Изменения состояния хостов (check-only период действует до завершения плана #1–#5).
- MCP-миграция portage-конфига как таковая (только снос ansible-рендера; bootstrap
  нового хоста — открытый вопрос TODO).
- починка устаревшего требования spec `workstation/hyprland` про установку hy3
  механизмом роли portage (известный остаток change'а rewrite-portage-spec).
- Аддитивность `group_packages` между группами (открытый вопрос шага #2).
- `homed_zigbee_key` (заметка в TODO.md, отдельная правка).
- Консолидация `deploy-*.yaml` в `play.yaml`.

## Decisions

### D1. Фазы и протокол проверки

Порядок: **(a) механика → (b) повышения → (c) расплющивание + portage → (d) firewall +
observer → финал (удаление)**. Каждая фаза самодостаточна: прогоняется, проверяется,
коммитится отдельно (откат = git-revert фазы).

Протокол verification на каждой фазе:

1. **Golden-дамп до начала работ**: расширить список хостов `dump-merged-vars.yaml`
   представителями всех слояжных паттернов: текущие gate, spc, cephos-mirzamon, wpc
   **+ ai, sdr, eee-linux, elena-notebook, ip-camera-cube, pi-camera-3dp**. Снять
   `before`-снимок (merged_vars-дерево + выбранные нативные переменные — см. D2).
2. После каждой фазы — новый дамп; diff = только ожидаемое (переименования/переезд
   объявлений), значения identичны.
3. `grep -rn "merged_vars" roles/ *.yaml tests/` — счётчик падает до нуля к финалу.
4. `python3 -m unittest discover -s tests`; `ansible-playbook --syntax-check` по
   затронутым плейбукам; `--check --limit <host>` по затронутым ролям.
5. **Render-пробы** шаблонов, которые `--check` не рендерит: read-only плейбук рендерит
   изменённый шаблон на представительском хосте (template + delegate_to localhost),
   diff с before-рендером. Обязательно для: nftables.rules.j2 (gate), observer
   config.yaml.j2 (gate), make.conf-соседей не требуется (удаляются).

Почему не «снести всё за один прогон»: 577 вхождений, 125 файлов, 4 разных механизма
замены — фазы с отдельными gate'ами позволяют локализовать регрессию.

### D2. Каталог паттернов замены

| # | Паттерн | Когда | Механика |
|---|---------|-------|----------|
| P1 | Нативная ролевая/хостовая переменная | консёрн читает только своя роль; объявления уже в нативном слое | `merged_vars.X` → `X`; объявления не двигаются |
| P2 | Повышение в `group_vars/all/<concern>.yaml` | кросс-ролевые чтения defaults чужой роли | дерево/листья переезжают из role defaults в group_vars/all; роль сохраняет только `packages`-манифест; host-оверрайды — полные структуры (P3) |
| P3 | Расплющивание (полные структуры) | host_vars частичен и нативно замещает переменную целиком | host_vars получает полную effective-структуру (defaults+оверрайд), сверка дампом |
| P4 | Непересекающийся сплит в top-level | разные группы/роли объявляют НЕпересекающиеся под-ключи одного дерева | под-ключи становятся независимыми top-level переменными; слияние не нужно — ключи никогда не конфликтовали (проверено) |
| P5 | Удаление (не миграция) | мёртвые ссылки, осиротевшие объявления, шум без потребителей | удаляем |

Инструмент сверки «нативные == merged»: дамп-плейбук дополняется вторым файлом
`native-vars-<prefix>-<host>.json` со списком затронутых нативных переменных хоста
(составляется по фазам); before-снимок фиксирует и tree, и native — после каждой фазы
сверяется пара (native после == tree до).

### D3. Консёрн `firewall` — P4 (сплит), host-часть уже нативна

Факты: 18 group-файлов объявляют по одному уникальному под-ключу
`<group>_to_internet` (all, android, cameras, …, workstations_linux, yandex);
19 host-файлов — `host_to_internet` (17 хостов) или `to_host` (gate, sdr);
потребитель — только шаблон nftables.rules.j2 роли firewall. Шаблон уже читает
host-часть нативно (`hostvars[h].firewall.host_to_internet`), а group-часть —
через `hostvars[h].merged_vars.firewall[group_varname]`, где `group_varname` он
строит сам (`group_name + '_to_internet'`).

Решение:

- Группы: `firewall: {<group>_to_internet: ...}` → top-level `<group>_to_internet: ...`
  в тех же group-файлах. Конфликты исключены by construction (уникальные имена).
- Хосты: `firewall: {host_to_internet|to_host: ...}` остаётся как есть — на каждый хост
  `firewall` объявлен единственным источником (host_vars), нативное замещение не ломает.
- Шаблон: group-секции — `hostvars[group_hosts|first][group_varname]` (вместо
  `.merged_vars.firewall[...]`), проверка `'firewall' in host` → `group_varname in host`;
  to_host-секция (gate/sdr, рендер на самом хосте) — `firewall.to_host`.
- Мёртвый блок `router_paths` (Jinja-комментарий, строки ~378–386) — удалить (P5).

Альтернативы: (i) оставить вложенность `firewall` и собирать фрагменты в роли из
`group_names` — сложнее, тот же результат; (ii) полные структуры firewall на каждый
хост — потеря группового переиспользования, 19 файлов вместо 18+2. Отклонены.

Spec `gate/firewall` требований к структуре переменных не фиксирует — дельта не нужна.

### D4. Консёрн `observer` — P4 (фрагменты), склейка конкатенацией

Факты: `observer.entryes.journald` объявлен в group_vars/all (11 записей) И
host_vars/gate (4 записи); имена не пересекаются (проверено) → плагин делает union
(host-first). `observer.entryes.logfile` — group_vars/gentoo (5). `entryes.grafana` —
только gate. Хосты in all+gentoo одновременно (ai, gate, spc, eee-linux) → нативно
победит одна группа, journald или logfile потеряется.

Решение (фрагменты в независимые top-level переменные, имя_конфликта нет):

- group_vars/all: `observer_journald` (11 записей);
- group_vars/gentoo: `observer_logfile` (5);
- host_vars/gate: `observer_journald_extra` (4) + `observer_grafana` (listen);
- шаблон config.yaml.j2: journald-цикл = `observer_journald_extra | default([])
  + observer_journald` (host-first = семантика плагина; пересечений имён нет —
  проверено, дедупликация не требуется); logfile = `observer_logfile | default([])`;
  grafana-блок = `{% if observer_grafana is defined %}`.
- Мёртвый proxy-блок (строки 2–5, 9–17: `proxy3_secrets`, `three_proxy.ports.socks`,
  `external_interfaces_kis`) — удалить (P5).

Альтернатива: полный flatten host_vars/gate (копия 11 all-записей) — отклонена:
дублирование чужих данных в host-файле, drift при правках all.

### D5. Консёрн `windows` — P4 (сплит по ролям)

Факты: три роли объявляют непересекающиеся поддеревья `windows`: packages →
`{packages}`, windows_oem → `{oem}`, windows_tune → `{pagefile, tune}`;
host_vars/elena-notebook → `{oem, users}` (users не объявлен ни одной ролью —
только хост). Потребители: packages (windows.packages.wide/user, windows.users),
windows_oem (windows.oem.*), windows_tune (windows.tune.*, windows.pagefile?).

Решение: сплит в `windows_packages` (defaults роли packages), `windows_oem`
(defaults роли windows_oem), `windows_tune` (defaults роли windows_tune);
elena-notebook: `windows_oem` (полная структура — P3) + `windows_users`.
Переменная-обёртка `windows` исчезает. Повышение в group_vars не нужно: каждая
роль читает своё дерево, хост-оверрайд нативен.

### D6. Portage — снос рендера (P5 для объявлений), по решению оператора

Сносим из роли `portage` (spec `system/portage`: «portage-конфиг ведёт MCP; repo =
манифест; Ansible = read-only проверка»):

- tasks: «Определяем/замоминаем флаги cpu» (cpuid2cpuflags питает только make.conf),
  `prepare_portage.yaml` (каталоги portage-дерева + package.* — тоже конфиг portage),
  «Генерируем make.conf», «Принимаем все лицензии» (package.license), include
  `make_ansible_repository` (repos.conf overlay-репозитория);
- templates: `make.conf.j2`, `repos.conf/repo.conf.j2`, `repo/profiles/repo_name.j2`;
- `install_ebuild.yaml` — **внимание**: его включают три роли (mikrotik_exporter,
  smartctl_exporter, nftables_exporter) через `include_role: portage,
  tasks_from: install_ebuild`. Снос install_ebuild требует правки этих трёх ролей
  (убрать include; их `packages`-манифесты продолжают проверяться check_packages).
  Установка overlay-пакетов переходит в зону MCP/bootstrap (открытый вопрос TODO);
- оставляем: `check_packages.yaml` (self-check манифеста), import logrotate (elog) —
  лог-ротация не является portage-конфигом.

Осиротевшие объявления `portage:` удаляются (P5): role defaults (блок portage;
`packages:` остаётся), `group_vars/workstations_linux/portage.yaml` и
`host_vars/{ai,eee-linux,gate,sdr,spc,wpc}/portage.yaml` — во всех семи файлах
единственный ключ `portage` → файлы удаляются целиком.

Принятый риск: хосты перестают получать автоматический make.conf/repos.conf — в период
check-only это ни на что не влияет; целевая картина (MCP) это предусматривала.

### D7. Кросс-ролевые повышения (фаза b) — P2, дерево целиком

Почему дерево целиком, а не отдельные листья: после повышения и host-оверрайда
(полные структуры, P3) у консёрна остаётся один источник на хост
(group-default или host-override), без гибридов «листья в group_vars + остальное
в role defaults», которые расходятся.

| Консёрн | Чего не хватает для нативной видимости | Куда | Host-оверрайды (полные, P3) |
|---|---|---|---|
| `tor` | читают 3proxy, bind, firewall | group_vars/all/tor.yaml | — |
| `xorg` | читает awesome (fonts/icons/options/videocards) | group_vars/all/xorg.yaml | spc, eee-linux, wpc |
| `hyprland` | читают flameshot, kitty, wayland (theme/theme_dir) | group_vars/all/hyprland.yaml | spc (theme+primary_monitor → полное дерево) |
| `ntpd` | читает ntp | group_vars/all/ntpd.yaml | — |

Не требуют повышения (ошибочно были в черновике proposal — исправлено):

- `hardware`: фактические значения (storage/video) живут в host_vars (видны всем
  нативно); default роли smartctl_exporter `{storage: [...]}` — фолбэк для хостов без
  своего файла; кросс-ролевой потребитель `video` читает `hardware.video` из host_vars.
  Мера: в роли video добавить `| default([])` к `"nvidia" in hardware.video`
  (хост без hardware-переменной не падает).
- `monitoring`: уже в group_vars/all — только снять префикс (P1).
- `three_proxy`: кросс-ролевой потребитель только мёртвый (observer proxy-блок) —
  P1 + удаление мёртвого блока.
- `dist_difference`: читает только nginx (свои defaults, P1); копия в defaults роли
  node_exporter — мёртвая, удалить (P5).

### D8. Матрица консёрнов (потребители = authoritative список, 37 ключей)

Из 96 top-level ключей role-defaults merged_vars потребителей имеют ~37; остальные
~59 (homed_*, zigbee2mqtt_*, yandex2mqtt_*, mqtt_*, observer_*-скаляры, config,
icmp/input rates и т.п.) читаются только нативно внутри своих ролей — для merged_vars
они шум и исчезают вместе с плагином без миграции (отдельная проверка в фазе (a):
`grep` по каждому ключу перед удалением плагина не требуется — плагин удаляется
последним, когда потребителей ноль).

| Консёрн | Паттерн | Консёрн | Паттерн |
|---|---|---|---|
| firewall | D3 (P4) | wayland | P1+P3 (host spc полный) |
| observer | D4 (P4) | pipewire | P1+P3 (host spc полный) |
| windows | D5 (P4) | ly | P1+P3 (host spc полный) |
| portage | D6 (снос) | hyprland | D7 (P2+P3) |
| tor | D7 (P2) | xorg | D7 (P2+P3) |
| ntpd | D7 (P2) | grub2 | P1+P3 (5 хостов) |
| hardware | D7-мера (P1+P3) | node_exporter | P1+P3 (6 хостов) |
| monitoring | P1 | journald | P1 (аудит вложенных объявлений) |
| network | P1 (host_vars нативны; hostvars[h] вместо hostvars[h].merged_vars) | hard_disks | P1 (host_vars elena-notebook) |
| stream_paths/dvr/users/zsh/kernel/auth | P1 (hostvars-паттерн: cameras_site, fail2ban, video_processing, neolink) | bind, nginx, wiki, locale, logrotate, octoprint, klipper, telegraf, minecraft, factorio, flameshot, kitty, grafana, mikrotik_exporter, wmi_exporter, smartctl_exporter, nftables_exporter, three_proxy | P1 (ролевые) |
| dist_difference | P1 (nginx) + P5 (копия в node_exporter) | router_paths, proxy3_secrets (observer), packages-union | P5 (мёртвые/шум) |

Self-check'и `merged_vars[ansible_role_name].required_binaries/required_paths`
(wayland, pipewire, ly, kitty, flameshot, hyprland) → прямое чтение своей переменной
(`flameshot.required_binaries` и т.д.) — P1; комментарии «ключ merged_vars совпадает
с именем роли» в этих файлах обновить или удалить.

### D9. Секреты — guardrail

- Ленивые vault-ссылки (`{{ minecraft_secrets.rcon_pw }}`, `{{ proxy3_secrets.users }}`
  и т.п.) мигрируют как ссылки, не значения (аудит трёх слоёв выполнен: литеральных
  секретов в консёрнах нет; единственное исключение `homed_zigbee_key` — вне скоупа,
  TODO.md).
- Повые файлы group_vars/all (повышения D7, фрагменты D4) — открытые, без vault-содержимого.
- Проверка в задачах финала: `python3 -m tests.test_secret_policy` зелёный.

### D10. Финальное удаление

- `vars_plugins/merged_vars.py`, `vars_plugins/__pycache__/`, `tests/test_merged_vars.py`;
- `plugins/vars/` (`.pyc`-артефакты 2020 года + `__pycache__`);
- `dump-merged-vars.yaml` — после последнего golden-сравнения (дамп опирается на саму
  переменную `merged_vars`);
- spec `inventory/merged-vars` — retirement через архивацию change'а (дельта REMOVED
  уже написана);
- TODO.md: отметить шаг #4 выполненным.

## Risks / Trade-offs

- [Частичные host-структуры после P3 расходятся с group/role-defaults при будущих
  правках] → native-семантика Ansible («хост объявляет всю структуру») становится
  явной; before/after-дампы ловят расхождение при миграции; объём — ≤6 файлов на
  консёрн.
- [`--check` не рендерит шаблоны — латентные ошибки выживут проверку] → render-пробы
  (D1.5) для всех изменённых templates на representatives-хостах; diff с before-рендером.
- [Нативное замещение молча теряет ключи там, где был deep-merge] → полный before-дамп
  всех затронутых хостов до фаз (a); после каждой фазы — diff native-vs-tree.
- [Динамический доступ `hostvars[h][group_varname]` в nftables-шаблоне] → render-проба
  на gate (единственный хост, где рендерится шаблон); `--syntax-check` не ловит runtime.
- [Повышения в group_vars/all видны всем хостам] → принято (решение оператора);
  значения — генерик-дефолты; не-gentoo хосты их не потребляют.
- [Снос install_ebuild ломает три exporter-роли] → правка include в тех же задачах
  фазы (c); их packages-манифесты остаются на проверке; установка — MCP/bootstrap.
- [Порядок observer-правил после конкатенации] → host-first, как у плагина; имена
  не пересекаются (проверено) — порядок внутри union не влияет на match-семантику.
- [Расширение дампа на elena-notebook/windows-хост] → winrm-хост может быть
  недоступен; дамп требует только inventory+vars-парсинг (gather_facts: false) —
  работает без подключения к хосту.

## Migration Plan

1. **Pre-flight**: расширить хосты дампа; снять before-снимки (tree + native);
   зафиксировать render-пробы before (gate: nftables, observer).
2. **Фаза (a)**: P1-переименования + hostvars-паттерн + P5-мёртвые блоки;
   verify: grep-счётчик, unittest, syntax-check, дамп-diff, render-проба observer
   (после удаления proxy-блока).
3. **Фаза (b)**: P2-повышения (tor, xorg, hyprland, ntpd) + потребители;
   verify: дамп-diff, render-пробы (awesome-шаблоны на хосте с xorg, flameshot/kitty
   theme-загрузка на spc).
4. **Фаза (c)**: P3-flatten (grub2, node_exporter, wayland, pipewire, ly, hardware,
   hyprland/xorg host-деревья) + D6 portage-снос (роли portage + 3 exporters);
   verify: `--check --limit gate --tags portage` доходит до check_packages и не
   содержит template-задач; дамп-diff.
5. **Фаза (d)**: D3 firewall + D4 observer; verify: render-проба nftables.rules.j2
   на gate (diff с before — ожидаются только мёртвый router_paths-блок и переименования
   источников), render-проба observer-конфига.
6. **Финал**: grep «merged_vars» в roles/*.yaml/tests пуст; удалить плагин, тесты,
   дамп, .pyc; unittest зелёный; `python3 -m tests.test_secret_policy`; TODO.md.
7. **Archive**: `openspec-archive-change` — синк дельт (retirement
   `inventory/merged-vars`, MODIFIED в workstation/*), затем проверка
   `openspec list --specs` / `openspec show`.

**Rollback**: git-revert соответствующей фазы; состояние хостов в период change'а не
менялось (check-only), откатывать на хостах нечего.

## Open Questions

- Bootstrap нового Gentoo-хоста после сноса ansible-рендера portage (первичная настройка
  repos.conf/make.conf до передачи управления MCP) — зафиксирован в TODO.md, на этот
  change не влияет (рендер и так мёртв в период check-only).
- Точный состав native-vars-списка для дампа по фазам — уточняется в задачах
  (не меняет подход).