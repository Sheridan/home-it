# Design

## Context

Шаг #2 плана LLM-миграции (TODO.md); мотив — в proposal.md. Текущее состояние:

- **Шаг #1 готов** (коммит `e24c5c6`): `library/portage_state.py` — read-only проверка атома
  по vdb (установлен, собранный USE, keyword), `supports_check_mode=True`, structured-отчёт
  (`matches`, `drift[]`, `msg`), решение о падении на вызывающей стороне (`assert`).
  Параметры модуля покрывают текущий формат манифеста 1:1.
- **Объявления пакетов сейчас**: ~42 роли с inline `package: {...}` или loop-списком в tasks
  (все через `include_role: portage, tasks_from: install_package` → `library/portage_package.py`,
  emerge) + `merged_vars.portage.packages` (8 записей из `roles/portage/defaults/main.yaml`,
  вложенно под ключом `portage:`; потребители — `roles/packages/tasks/gentoo.yaml` и
  `roles/portage/tasks/main.yaml`).
- **merged_vars-plugin** (`vars_plugins/merged_vars.py`) сканирует top-level ключи всех
  `roles/*/defaults/main.yaml` и сливает их в дерево `merged_vars`; при совпадении ключа у
  двух ролей — warning (later-wins), списки сливаются по ключу `name`.
- **Жёсткое правило периода переделки**: любые прогоны — только `--check`/read-only, мутации
  хостов запрещены (действует до завершения шагов #1–#5).
- **Inventory**: группа `gentoo` = ai, gate, spc, eee-linux; spc одновременно в
  `devops`, `linux_dhcpcv6`, `workstations_linux`, `workstations_wayland`.
- **Spec `system/portage`** содержит 4 требования, мандатующих поведение `portage_package`
  (установка, package.use-дельта, check_mode установки, логи emerge) — их снимет шаг #3.

## Goals / Non-Goals

**Goals:**

- Единый репозиторный манифест в трёх слоях (role `packages` / `group_packages` / `host_packages`).
- Drift пакетов виден в `--check` и роняет прогон (детектор — Ansible, исправитель — mcp-gentoo).
- `play.yaml` — универсальная точка входа с проверкой host/group-пакетов.
- Полное удаление установочного пути из Ansible (модуль, задачи, потребители).

**Non-Goals:**

- make.conf / глобальный USE / portage-конфиг: рендер роли `portage` НЕ трогаем (переезд на MCP
  и снятие spec-требований — шаги #3/#5).
- Spec `system/portage` и `inventory/merged-vars` не изменяются.
- Снос merged_vars (шаг #4), правила LLM-workflow (шаг #5), деплой mcp-gentoo.
- Аддитивность `group_packages` между несколькими группами (решается по факту, см. Open Questions).
- Windows/chocolatey-ветка (`merged_vars.windows.packages`) — отдельная предметная область.

## Decisions

### D1. Голый `packages:` в defaults ролей (role-local), плагин merged_vars не правим

Записи зависимостей роли живут в голем top-level ключе `packages` файла
`roles/<role>/defaults/main.yaml` — Ansible-роли его видели role-local; конвенция:
group/host-слои никогда не определяют голое `packages` (коллизий в native-precedence нет).

**Побочный эффект (принят)**: merged_vars-plugin сливает top-level ключи всех role defaults,
поэтому ~40 роллей с `packages:` дадут разовый пакет warning'ов «key 'packages' defined in
both...» и union-переменную `merged_vars.packages`, которой никто не пользуется.

Альтернативы: (а) патч плагина — пропускать ключ `packages` (отвергнуто: merged_vars всё равно
сносится в #4, не инвестируем); (б) неймспейс-ключи по имени роли (`bind.packages`) —
отвергнуто: два источника истины (role-local переменная vs дерево merged_vars) и поломка
host-level переопределений; (в) терпеть warnings молча, не документируя — отвергнуто,
фиксируем здесь, чтобы никто не «чинил» это по пути.

### D2. Формат записей — текущий, без явного `keyword`

`name`, `state`, `use.enabled/disabled`, `unstable`, `x86_as_amd64` — один в один параметры
`portage_state` (mapping уже существует в `install_package.yaml`). Альтернатива — явное поле
`keyword`: отвергнуто (переоткрывать API модуля шага #1; реальное потребление появится с
пинами версий — тогда и вводить). Формат записей страж repo-тестом
`tests/test_package_manifest.py`: обход `roles/*/defaults/main.yaml` (голый `packages`) и
host/group vars — каждая запись: `name` вида `category/package`, допустимые ключи
(`name`, `state`, `use`, `unstable`, `x86_as_amd64`), `state ∈ {present, absent}`,
`use.enabled/disabled` — списки строк; запускается в общем `unittest discover`.

### D3. `group_packages` — один победитель (нативный precedence)

Проектируем как «в одной группе одна переменная»: если хост входит в несколько групп,
определивших `group_packages`, нативный Ansible оставит одно значение (молча). Аддитивность
не реализуем. Альтернативы: слияние через merged_vars (противоречит #4), кастомная агрегация
по `ansible_group_names` в play.yaml (сложно и хрупко). Решение обратимо, см. Open Questions.

### D4. Общая check-задача `roles/portage/tasks/check_packages.yaml` + set_fact на вызывающей стороне

Одна реализация loop + `portage_state` + `assert` для всех ролей.

**Механика (исправлена при реализации, пилот bind)**: передача списка через
`vars: {packages_to_check: "{{ packages }}"}` на `include_role` НЕ работает —
vars на include_role вычисляются лениво в контексте включённых задач, где
`packages` разрешилось бы в defaults самой portage-роли (затенение): прогон
bind молча проверял 8 инструментов portage вместо `net-dns/bind`. Корректная
идиома — разрешить список `set_fact`'ом в контексте вызывающей роли (там
`packages` — defaults вызывающей роли), затем include без vars:

```yaml
- name: Готовим манифест пакетов к проверке
  set_fact:
    packages_to_check: "{{ packages }}"
  tags: [packages]

- name: Проверка пакетов
  include_role:
    name: portage
    tasks_from: check_packages
  tags: [packages]
```

Внутри самой роли portage (self-check) допустим прямой vars на include — там
`packages` разрешилось бы корректно. Тег `packages` на обеих задачах сохраняет
работоспособность `--tags packages`.

Mapping записи → параметры модуля повторяет `install_package.yaml` (`use.enabled` →
`use_enabled` и т.д.), `state` прокидывается (включая `absent` для layman).

Альтернатива: inline loop+assert в каждой из ~42 ролей — отвергнуто (42 копии одной логики).

### D5. Дефолты `[]` — фильтры `| default([])`, без файла в group_vars/all

Стартовый шаг play.yaml и check-задача используют `{{ (group_packages | default([])) + (host_packages | default([])) }}`.
Альтернатива — `host_packages: []`/`group_packages: []` в `group_vars/all`: отвергнуто
(дефолт хостовой переменной в group-слое — hacksy; фильтры явные и локальные).

### D6. play.yaml: `hosts: all`, без vault, guard по `ansible_os_family`

Минимальный плейбук: `gather_facts: true` (нужен `ansible_os_family`), без `vars_files`
(проверка пакетов vault-переменных не требует). Guard `when: ansible_os_family == 'Gentoo'`
— не-gentoo хосты (Windows/Android/Mikrotik) проходят автоматически. Реальные прогоны —
всегда с `--limit` (правило репозитория); без лимита прогон теоретически тронет все хосты
inventory (только read-only facts) — в шапке play.yaml оставляем комментарий.

Альтернатива `hosts: gentoo`: отвергнуто — TODO фиксирует универсальную точку входа
под произвольный `--limit`. Паттерн `any`, впервые указанный в плане, невалиден в
Ansible (не матчит хостов) — используется `all`.

### D7. Полный снос установочного пути в этом change

Удаляем: `library/portage_package.py` (448 строк), `tests/test_portage_package.py`,
`roles/portage/tasks/install_package.yaml`, gentoo-ветку `roles/packages`
(`roles/packages/tasks/gentoo.yaml` + её единственное поведение для Gentoo), цикл установки
в `roles/portage/tasks/main.yaml`, `{ role: packages }` из `deploy-gate.yaml`,
`deploy-linux-servers.yaml`, `deploy-linux-workstations.yaml`. Роль `packages` остаётся
только ради Windows-ветки (`deploy-windows-hosts.yaml`).

Альтернатива: оставить модуль dormant до #3 — отвергнуто пользователем (мёртвый код +
ambiguity «кто ставит пакеты»). Временный разрыв spec/код в `system/portage` (4 требования
опишут удалённый модуль) принимается осознанно: change #3 идёт сразу за этим.

### D8. Механика миграции ~42 ролей

Запись `package: {...}`/loop из tasks переносится в `packages:` defaults роли (для ролей без
`defaults/main.yaml` — создаётся файл; существующие top-level ключи файлов не трогаем,
голый `packages` добавляется рядом). Задача установки заменяется вызовом check-задачи (D4).
Пилот: 2–3 роли (предлагаю `htop` — простой, `bind` — с USE, `telegraf` — unstable+x86_as_amd64),
затем батчи по 5–10 ролей с коммитом на батч. `htop` остаётся ролью (конфиг htoprc), его
пакет — role `packages` (пример «htop в group_packages» из TODO — иллюстрация концепции,
не перенос роли).

### D9. 13 «полезных пакетов» роли packages → `group_packages` группы gentoo

Факт, вскрытый при реализации: `merged_vars.portage.packages` — union ДВУХ источников:
8 записей из `roles/portage/defaults/main.yaml` (мигрируют в голый `packages:` той же
роли, D1) и 13 «полезных пакетов» из `roles/packages/defaults/main.yaml` (вложенно
`portage.packages:`). После удаления gentoo-ветки роли packages (D7) эти 13 записей
остаются без потребителя. Решение (согласовано с оператором): перенести их в
`group_packages` файла `group_vars/gentoo.yaml` — манифест продолжит проверяться
стартовым шагом play.yaml. Принятая разница наборов: группа `gentoo` (ai, gate, spc,
eee-linux) отличается от старого набора потребителей (gate, servers_linux,
workstations_linux): ai получит пакеты впервые; cephos-*, spc-qemu-br, dlb перестанут
проверяться. Точное повторение старого набора ради этого не оправдано (новая группа в
inventory — вернёмся по факту, см. Open Questions).

## Risks / Trade-offs

- [Warnings merged_vars на каждом прогону (~39 строк) + union `merged_vars.packages`] →
  принят как временный шум до #4; зафиксирован в D1, чтобы никто не чинил плагин по пути;
  в golden-сравнении `dump-merged-vars` этот diff ожидаем.
- [Спеки `system/portage` описывают удалённый `portage_package` до шага #3] → #3 следует
  сразу за этим change (зависимость в TODO); отмечено в proposal Impact.
- [Затенение `packages` в контексте portage-роли (include_role)] → вскрыто пилотом:
  ленивый vars на include_role резолвился в defaults portage (bind проверял не свой
  список); D4 (исправленная версия): set_fact в контексте вызывающей роли; пилотные
  роли проверены на хосте до масс-миграции.
- [Переходное состояние во время миграции (часть ролей ещё на старом установщике)] → все
  прогоны и так только `--check`; старый модуль check_mode поддерживает; батчи независимы.
- [Check-only период: drift, найденный при верификации, нельзя починить Ansible-деплоем] →
  drift докладывается пользователю; починка через mcp-gentoo только с его разрешения;
  «догонять» деплой самостоятельно запрещено (AGENTS.md).
- [`hosts: all` в play.yaml без `--limit` — факты на всех хостах inventory] → практически
  всегда `--limit`; guard по `ansible_os_family`; комментарии в шапке play.yaml.
- [`--tags packages` в deploy-плейбуках больше не триггерит роль `packages` (gentoo-ветки нет)] →
  tag сохранён на per-role check-задачах, семантика «проверить пакеты затронутых ролей»
  сохраняется.

## Migration Plan

Порядок repo-правок (мутируются только файлы репозитория; хосты — только read-only `--check`):

1. **Фундамент**: baseline golden-дампа; `roles/portage/tasks/check_packages.yaml` (D4);
   создание `play.yaml` (D5/D6); страж формата `tests/test_package_manifest.py` (D2).
2. **Роль portage + переподключение потребителей** (одним шагом — иначе промежуточное
   состояние с битой ссылкой на `merged_vars.portage.packages`): голый `packages:` в defaults
   роли portage; self-check вместо цикла установки в `roles/portage/tasks/main.yaml`; удаление
   gentoo-ветки `roles/packages` и `{ role: packages }` из трёх deploy-плейбуков.
3. **Пилот**: миграция 2–3 ролей (htop, bind, telegraf) + верификация
   `--check --limit` на gentoo-хосте.
4. **Масс-миграция**: остальные 36 ролей батчами (коммит на батч).
5. **Снос**: удаление `portage_package.py`, `test_portage_package.py`, `install_package.yaml`
   (к этому моменту потребителей нет).
6. **Верификация (только read-only)**:
   - `python3 -m unittest discover -s tests -v`;
   - `ansible-playbook play.yaml --check --limit <ai|gate|spc|eee-linux>`;
   - `--check --limit <хост> --tags packages` для пары мигрированных ролей;
   - golden `dump-merged-vars.yaml` до/после: ожидаемый diff — исчезновение `portage.packages`,
     появление union `packages` + warning'и (D1);
   - `python3 -m tests.test_secret_policy`.

**Rollback**: только git-revert коммитов change'а — состояние хостов за период не менялось
(check-only), откатывать на хостах нечего. Промежуточные коммиты батчей независимы: каждый
батч — валидное состояние (старые install-задачи удалённых ролей заменены на check, а
модуль `portage_package` удалён только на шаге 5, когда потребителей нет).

## Open Questions

- **Аддитивность `group_packages`**: если реальное пересечение наборов двух групп у одного
  хоста появится — вернуться к выбору (конвенция непересечения vs кастомная агрегация).
  На спеки/подход/задачи этого change'а не влияет (решение D3 зафиксировано как «один
  победитель»).
- **Разница наборов `group_packages` группы gentoo** (D9): старый потребитель «полезных
  пакетов» (gate, servers_linux, workstations_linux) ≠ группа gentoo (ai, gate, spc,
  eee-linux) — cephos-*, spc-qemu-br, dlb вне проверки; если packages им реально нужны —
  вернуться к выбору (новая группа vs host_packages точечно).