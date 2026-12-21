# Tasks

## 1. Модуль `portage_state`: параметр `check_keyword`

- [x] 1.1 `library/portage_state.py`: добавить опциональный параметр `check_keyword`
  (bool, default `yes`) в `argument_spec` и DOCUMENTATION; при `check_keyword=False`
  `keyword_expected` остаётся `null` (keyword-сверка не выполняется, drift по keyword
  не формируется). Verify: `python3 -m unittest discover -s tests -v` — существующие
  тесты зелёные.
- [x] 1.2 Тесты `tests/test_portage_state.py`: кейс «`check_keyword=False` + пустые
  installed keywords → matches=True, keyword_expected=None»; кейс «default → поведение
  как сейчас (keyword сверяется)». Verify: новые тесты проходят, прогон тестов зелёный.
- [x] 1.3 `roles/portage/tasks/check_packages.yaml`: проброс
  `check_keyword: "{{ item.check_keyword | default(True) }}"` в задачу `portage_state`.
  Verify: `ansible-playbook play.yaml --list-tasks` без ошибок; поведение проверяется
  в задаче 5.2.

## 2. Манифест пакетов и inventory

- [x] 2.1 Read-only проверка на spc: принимает ли `vartree.match` atom с фиксацией
  версии (`=app-admin/mcp-gentoo-9999`) — ad-hoc python с portage vdb (только чтение).
  Результат: в записи манифеста используется пин `=app-admin/mcp-gentoo-9999`, если
  match работает, иначе голое имя `app-admin/mcp-gentoo` (design, Open Questions).
  Verify: команда выполнена, решение зафиксировано в тексте задачи/комментария.
  **Результат (2026-12-21):** ad-hoc зонд `ansible spc -m shell` (read-only,
  `vartree.vardbapi().match`): `=app-admin/mcp-gentoo-9999` →
  `['app-admin/mcp-gentoo-9999']`, голое имя → тот же CPV.
  **Решение: в манифесте — пин `=app-admin/mcp-gentoo-9999`.**
- [x] 2.2 Запись пакета в манифест: `{name: <атом из 2.1>, check_keyword: false,
   use: {enabled: [usb, smartctl, btrfs]}}` с комментарием-источником требования
   (оператор: usb+smartctl всем, btrfs — где есть btrfs; root-fs обоих хостов — btrfs).
   **Ревизия (решение оператора на контрольной точке 5.3, 2026-12-21):** запись
   размещена в голом `packages` defaults роли `roles/mcp-gentoo/defaults/main.yaml`
   — конвенция трёх независимых слоёв (spec `system/package-manifest`, TODO.md):
   зависимость роли → role-local `packages`, проверяется внутри роли; стартовый
   шаг play.yaml проверяет union `host_packages + group_packages`; `host_packages`
   — мелкие инструменты хоста. Первоначальная редакция tasks (запись в
   `host_packages` host_vars/spc|ai) отменена; host_vars возвращены к исходному
   состоянию (git diff пуст).
   Verify: `ansible-inventory --host spc`/`--host ai` — записей в `host_packages`
   нет; ролевой прогон 5.2 видит запись из defaults (дрейф по USE — штатно);
   `python3 -m unittest discover -s tests` и `python3 -m tests.test_secret_policy`
   зелёные.
- [x] 2.3 `inventory.ini`: новая группа `[mcp_gentoo]` = spc, ai; комментарий:
  gate/eee-linux добавляются после bootstrap пакета и токенов в vault (отдельный change).
  Verify: `ansible-inventory -i inventory.ini --list` содержит группу с двумя хостами;
  `ansible-inventory --host gate` в группу не входит.

## 3. Роль `mcp-gentoo`

- [x] 3.1 Каркас `roles/mcp-gentoo/`: `defaults/main.yaml`
  (`mcp_gentoo_server_host: internal_0` — bind-интерфейс по умолчанию; при необходимости
  константы имени пакета/атома для сообщений), `handlers/main.yaml`
  (restart сервиса `mcp-gentoo`), `templates/etc/portage/mcp-gentoo.toml.j2` (заготовка).
  Verify: структура каталогов на месте; `ansible-playbook play.yaml --syntax-check`.
- [x] 3.2 Шаблон `templates/etc/portage/mcp-gentoo.toml.j2`: полная копия
  `deployment/config.example.toml` из checkout пакета (зафиксировать в шапке источника
  commit — на момент change'а HEAD `2116efe`, ключи сверены с прод-конфигами spc/ai),
  шаблонизируются только `[server].host` (`mcp_gentoo_server_host`) и `[server].token`
  (`mcp_gentoo[inventory_hostname]`); шапка комментария: источник, правило
  синхронизации при обновлении пакета, напоминание про opencode.json.
  Verify: локальный рендер (`ansible localhost -m template` с demo-переменными, без
  хостов) → diff с example отличается только строками host/token; все 52 ключа на месте.
- [x] 3.3 `tasks/main.yaml` роли (все задачи с тегом `mcp_gentoo`):
  (a) `include_vars: "{{ playbook_dir }}/vars/vault.yaml"` + assert наличия
  `mcp_gentoo[inventory_hostname]` (внятельное сообщение при отсутствии токена);
  (b) assert наличия записи `app-admin/mcp-gentoo` в `host_packages` хоста
  (иначе внятный fail — пустая выборка не должна означать pass);
  (c) `set_fact: packages_to_check` = отфильтрованная запись → `include_role: portage,
  tasks_from: check_packages` БЕЗ `vars:` (паттерн D4 package-manifest: затенение
  defaults); drift → падение прогона с читаемым отчётом;
  (d) template конфига `/etc/portage/mcp-gentoo.toml`, owner/group root, mode `0600`,
  `notify: restart mcp-gentoo`;
  (e) `systemd: name=mcp-gentoo enabled=yes state=started`.
  Verify: `--syntax-check`; полнота поведения — задачи 5.2–5.3 и 6.x.
  **Реализационная заметка (5.2):** паттерн D4 сохранён (список из `set_fact`,
  includ БЕЗ `vars:`), но `include_role: tasks_from` заменён на
  `include_tasks` + `apply: {tags: [mcp_gentoo]}`: в ansible-core 2.21 теги на
  задаче `include_role` НЕ наследуются включёнными задачами («not
  automatically inherited ... see apply»), и под `--tags mcp_gentoo` check-задачи
  молча фильтровались бы. apply сливает теги с собственными (проверено
  локальным экспериментом). Задачи `check_packages.yaml` дополнительно
  получили тег `packages` (иначе стартовый шаг play.yaml под `--tags packages`
  — пример в его же шапке — был silent no-op; предсуществующий баг). Design
  D4/D5 — требует аналогичной заметки при sync/archive.
  **Ревизия (решение оператора на контрольной точке 5.3, 2026-12-21):** задачи
  (b) (фильтр `host_packages` + assert наличия записи) и (c) объединены —
  роль проверяет собственный `packages` defaults (see ревизию 2.2); фильтр и
  assert не нужны (defaults статичны). Нумерация комментариев задач: (a) vault+
  токен, (b) проверка пакета, (c) конфиг, (d) сервис.
- [x] 3.4 `roles/mcp-gentoo/README.md`: назначение; порядок bootstrap нового хоста
  (оверлей babylon_5 в repos.conf + `package.accept_keywords` `**` +
  `emerge =app-admin/mcp-gentoo-9999` USE=`usb smartctl btrfs` — через MCP/вручную,
  НЕ Ansible; затем токен в vault + хост в группу `mcp_gentoo`); правило синхронизации
  шаблона при обновлении пакета (новый ключ → правка шаблона в той же операции);
  CONFIG_PROTECT/`.cfg-####`; ручная синхронизация `opencode.json` при ротации токена.
  Verify: README соответствует фактическому поведению ebuild (прочитать ebuild) и
  решениям design.

## 4. Встраивание в `play.yaml`

- [x] 4.1 `play.yaml`: после стартового шага проверки пакетов — `include_role:
  name: mcp-gentoo` с `when: inventory_hostname in groups['mcp_gentoo']` и
  `tags: [mcp_gentoo]`; комментарий: vault загружается внутри роли, play.yaml на
  уровне плейбука не требует vault (сохранить существующий комментарий D6).
  Verify: `ansible-playbook play.yaml --list-tasks --limit spc` показывает задачи роли;
  `--list-tasks --limit gate` — роль присутствует в списке, но excluded по guard
  (когда/if); `--syntax-check` зелёный.

## 5. Read-only верификация и контрольная точка

- [x] 5.1 Полные тесты: `python3 -m unittest discover -s tests -v` и
  `python3 -m tests.test_secret_policy` — зелёные. Verify: вывод команд приложен в
  отчёте оператору.
- [x] 5.2 `ansible-playbook play.yaml --check --diff --limit spc,ai --tags mcp_gentoo`
  (и `--tags packages` для стартового шага): ожидаемый результат — падение на проверке
  пакета с читаемым USE-дрейфом (spc: не хватает `smartctl`; ai: `usb`, `smartctl`,
  `btrfs`) — детектор работает штатно; мутаций нет (temporary rule периода переделки).
  Verify: вывод прогонов приложен в отчёте оператору; расхождение с ожидаемым
  разобрано/доведено до ожидаемого.
  **Результат (2026-12-21):** прогоны выполнены (read-only, `-u root` — ai
  доступен только root-ssh, у sheridan нет ключа; spc — sudo есть).
  `--tags mcp_gentoo`: падение ровно как ожидалось — spc: «не хватает требуемого
  USE-флага: smartctl»; ai: «usb; smartctl; btrfs»; `keyword_expected: null`
  (check_keyword: false работает), `changed=0` (мутаций нет).
  `--tags packages`: стартовый шаг теперь реально выполняется (починка тегов),
  но падает на ПРЕДсуществующем group-дрейфе `group_vars/gentoo.yaml` до
  mcp-gentoo-записи (список = group+host, group первым): spc — bind-tools не
  установлен; ai — systemd (policykit, cryptsetup), jq/bind-tools/nmap/whois/
  tcpdump/telnet-bsd не установлены, pciutils без USE dns. Дрейф не относится
  к change'у (group_vars не менялись; ai не покрыт deploy-*.yaml), починка =
  мутации хостов (через MCP, с разрешения оператора) — вынесено в отчёт
  контрольной точки 5.3. Drift mcp-gentoo подтверждён ролевым прогоном (D5:
  самостоятельность прогона под тегом mcp_gentoo).
  **Повторный прогон после ревизии 2.2/3.3 (2026-12-21):** `--tags mcp_gentoo`
  — ролевой прогон падает на проверке собственного `packages` defaults с тем же
  ожидаемым дрейфом (ai: `usb; smartctl; btrfs`; spc: `smartctl`), `changed=0`,
  задача-фильтр+assert удалены (стало 7 ok вместо 9 на хост); `--tags packages`
  — mcp-gentoo в union стартового шага больше не входит (0 вхождений в выводе),
  падение только на предсуществующем group-дрейфе (отдельный change).
- [x] 5.3 ⛔ **Контрольная точка (design D7, правило оператора):** остановиться и
  позвать оператора на просмотр — показать код роли, шаблон, diff, выводы 5.1–5.2,
  план починки (группа 6). До реакции оператора: не делать apply, не чинить пакеты
  через MCP, не трогать gate/eee-linux. Verify: оператор вызван и просмотрен результат;
  запись в tasks о передаче отчёта.
  **Реакция оператора (2026-12-21):** отчёт контрольной точки передан; решение —
  **ПАУЗА**, оператор читает код роли/шаблона; группу 6 не начинать до явного
  разрешения. Предсуществующий group-дрейф (находка 5.2) — отдельный change после
  этого (see Workflow follow-up). Apply не выполнялся, мутаций хостов нет.

## 6. Починка пакетов и деплой (только после явного разрешения оператора;
##    с учётом временного правила периода переделки)

- [x] 6.1 ai: восстановить видимость оверлея `babylon_5` (repos.conf) инструментами
  MCP (домен portage-конфига — MCP, не Ansible); затем через MCP переустановить
  `app-admin/mcp-gentoo` с USE `usb smartctl btrfs` (или пересобрать с новыми USE).
  Verify: `portage_state`/`emerge --info` на ai показывает требуемый USE; повторный
  `--check` (задача 5.2) на ai проходит по пакетной проверке.
  **Результат (2026-12-21, с разрешения оператора):** предпосылка про repos.conf
  устарела — оверлей babylon_5 portage видит: запись живёт в
  `/etc/portage/repos.conf/eselect-repo.conf` (проверено MCP list_repositories +
  read_file; пакет устанавливался оттуда в день разведки) — починка не потребовалась.
  USE-починка: flag_on (usb smartctl btrfs → package.use) + install_packages
  --newuse (=app-admin/mcp-gentoo-9999): merged 8 пакетов (7 зависимостей:
  usbutils, smartmontools, libusb, libltdl, mailutils, virtual/libusb, virtual/mailx
  + пересборка). inspect_package: installed_use ⊇ usb/smartctl/btrfs.
  Повторный `--check` на ai: «пакет соответствует желаемому состоянию», failed=0.
  MCP-сессия 2026.12.21/20.04.09.795 (journal: 2 записи + комментарий).
- [x] 6.2 spc: через MCP пересобрать `app-admin/mcp-gentoo` с USE `usb smartctl btrfs`
  (не хватает `smartctl`). Verify: как в 6.1 — `--check` на spc проходит по пакетной
  проверке.
  **Результат (2026-12-21):** flag_on + install_packages --newuse
  (=app-admin/mcp-gentoo-9999): merged 1 пакет (пересборка; smartmontools на spc
  уже был). inspect_package: installed_use ⊇ usb/smartctl/btrfs. `--check` на spc:
  «пакет соответствует желаемому состоянию», failed=0. MCP-сессия
  2026.12.21/20.04.09.794 (journal: 2 записи + комментарий). Примечание: в
  pretend-режиме резолвер показывал issues «missing keyword:
  app-admin/mcp-gentoo-9999» (и с bare-атомом) — advisories; реальный merge
  прошёл без проблем.
- [x] 6.3 Apply роли точечно: `ansible-playbook play.yaml --limit spc,ai --tags
  mcp_gentoo` (с разрешения оператора). Verify: на обоих хостах конфиг
  `/etc/portage/mcp-gentoo.toml` совпадает с рендером шаблона (token — из vault),
  сервис `enabled`+`active`, MCP endpoint отвечает (`opencode.json`-подключения живы);
  повторный `--check --diff` — без изменений.
  **Результат (2026-12-21, `-u root` — ai доступен только root-ssh):** apply
  прошёл: проверка пакета ok на обоих хостах; template changed (конфиг с repo-
  шапкой + vault-токеном, 0600, no_log); handler restart сервиса на обоих хостах;
  PLAY RECAP failed=0. Верификация: повторный `--check --diff` — changed=0,
  failed=0, template ok (конфиг на хосте == рендер шаблона — идемпотентно, токен
  не раскрывается); systemd ok (enabled+active); MCP endpoint отвечает —
  get_os_info на обоих хостах после рестарта (opencode.json-подключения живы,
  переподключились с vault-токеном).

## Workflow follow-up

- После реакции оператора на контрольную точку (5.3) и выполнения группы 6 —
  отметить шаг №6 (`mcp-gentoo` — роль + деплой) выполненным в `TODO.md`.
- Заархивировать change (`openspec-archive-change`) после просмотра оператором
  и apply; синкнуть спеки в `openspec/specs/` согласно archive-процедуре.
- Будущие change'ы (не блокируют этот): bootstrap gate/eee-linux; технический
  enforcement `protected_paths` (см. `workflow/llm-operations`); возможный
  автодетект live-ebuild в `portage_state`.
- Починка group-дрейфа `group_vars/gentoo.yaml` (обнаружен при верификации 5.2;
  spc: bind-tools не установлен; ai: systemd без USE policykit/cryptsetup, не
  установлены jq/bind-tools/nmap/whois/tcpdump/telnet-bsd, pciutils без USE dns;
  ai не покрыт deploy-*.yaml) — **отдельный change** (решение оператора,
  2026-12-21); роняет полный прогон play.yaml (без тегов) на spc/ai.
- Подключение к ai: только root-ssh (ключ sheridan не разложен; проверено
  ping/setup) — прогоны с `-u root`; spc — sudo есть (become работает).
  Возможная мелкая правка: `ansible_user` в group_vars или раскладка ключа —
  решение оператора отдельно.
- Package-check'ы deploy-* ролей под `--tags <роль>` не выполняются (теги на
  include_role не наследуются внутренними задачами, ansible-core 2.21;
  see заметку к задаче 3.3) — отдельное решение, в этом change не менялось.