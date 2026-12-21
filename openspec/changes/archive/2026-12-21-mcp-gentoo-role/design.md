# Design

## Context

Мотивация — см. proposal.md. Факты текущего состояния (собраны read-only-разведкой
перед этим change'ом):

- **spc/ai**: `app-admin/mcp-gentoo-9999` установлен вручную (live ebuild из оверлея
  `babylon_5`, github.com/Sheridan/babylon_5), сервис `enabled`+`active`, bind
  `internal_0:1337` (+IPv6-адреса интерфейса). Конфиги на обоих хостах — набор ключей
  идентичен текущему `deployment/config.example.toml` (13 секций, 52 ключа; у spc
  комментарии из старой ревизии — косметика). Токены: vault == хост == `opencode.json`
  (sha256 совпали) — рендер конфига из vault будет идемпотентным.
- **USE-дрейф против нового требования** `usb smartctl btrfs`: spc собран без
  `smartctl`; ai — только базовые флаги (без `usb`, `smartctl`, `btrfs`). Root-fs
  на обоих хостах — btrfs.
- **Оверлей**: на spc `/etc/portage/repos.conf/babylon_5.conf` есть (eselect-repo);
  на ai запись осиротела (`/var/db/repos/babylon_5` есть, conf нет) — emerge пакета
  на ai сейчас не сработает. Portage-конфиг — домен MCP (spec `system/portage`),
  в scope роли не входит.
- **Ebuild**: ставит systemd-unit и `/etc/portage/mcp-gentoo.toml` (копия example,
  `0600`, пакетный файл под CONFIG_PROTECT); `pkg_postinst` прогоняет keygen, но его
  grep-страж пропускает генерацию, если плейсхолдера в конфиге нет.
- **Конфиг строгий** (ADR 0033): все секции/ключи обязательны, лишний ключ тоже
  роняет старт; `[server].host` принимает имя интерфейса (бинд всех его адресов;
  interface/wildcard bind — без Host/Origin-фильтра, bearer-токен единственные
  ворота, ADR 0037/0038).
- **`portage_state`**: для `state=present` всегда сверяет keyword (ожидает стабильный
  keyword архитектуры) — на live-ebuild с `KEYWORDS=""` даёт ложный drift.
- **play.yaml** намеренно без vault (решение D6 change'а package-manifest; требование
  в spec `system/package-manifest`). ai не покрыт ни одним `deploy-*.yaml`.
- **Временное правило** AGENTS.md: период переделки — только `--check`, apply и
  любые мутации хостов запрещены без отдельного разрешения оператора.

Ограничения: секреты — только vault; конфиги хоста — только через repo+Ansible;
пакеты ставит только MCP/LLM с разрешения оператора.

## Goals / Non-Goals

**Goals:**

- Конфиг и сервис mcp-gentoo на spc/ai воспроизводимы из repo (идемпотентно,
  check-mode-safe), токен — из vault, bind-интерфейс — переменная.
- Состояние пакета (установленность + USE) входит в стандартный check-поток:
  drift роняет прогон с читаемой ошибкой; починка — через MCP.
- Контрольная точка: после постройки роли и встраивания — стоп и просмотр
  оператором (до apply и до MCP-починки).

**Non-Goals:**

- Установка/обновление/починка пакета задачами Ansible (запрещено spec).
- Починка осиротевшего repos.conf на ai и любых portage-конфигов (домен MCP).
- Хосты gate/eee-linux (нет токенов; bootstrap — открытый вопрос TODO).
- `protected_paths` (остаётся default `[]`; технический enforcement — будущий change,
  `workflow/llm-operations` допускает policy-level до него).
- Синхронизация `opencode.json` на control-machine (ручная; при ротации токена).
- Firewall для 1337 (порядок и так существующий: LAN-доступ уже открыт фактически).

## Decisions

### D1. Ansible не устанавливает пакет: проверка падает — LLM чинит через MCP

Роль не содержит emerge-задач (spec `system/package-manifest`: «в репозитории
SHALL NOT оставаться задач установки/удаления пакетов»). Проверка состояния —
стандартным модулем `portage_state` по записи `packages` defaults роли; drift → падение
прогона с отчётом; дальше LLM устанавливает/пересобирает через MCP с разрешения
оператора и повторный `--check` проходит.

*Почему не bootstrap-emerge в роли (gated-переменной):* bootstrap нового хоста —
это не один emerge, а оверлей (repos.conf) + `package.accept_keywords` `**`
(KEYWORDS="" у live-ebuild) + emerge, т.е. portage-конфиг — домен MCP; плюс правка
spec на исключение. На ai это уже видно: без conf оверлей не виден, emerge упал бы.
*Альтернатива « ставим руками и не проверяем»* — drift невидим, противоречит
check-first.

### D2. `portage_state`: явный параметр `check_keyword` (default `yes`)

Для live-ebuild'ов keyword-проверка отключается записью в манифесте
`check_keyword: false`. Альтернативы: (а) автодетект live-ebuild (версия 9999 /
пустой KEYWORDS в ebuild) — магия, требует чтения ebuild на цели; (б) пропуск
проверки при пустых установленных keywords — скрывает бы настоящий drift у
не-live пакетов с пустым KEYWORDS. Явный параметр — минимальное изменение модуля,
отчёт уже поддерживает `keyword_expected: null`; решение видно в самой записи
манифеста. Проброс: `roles/portage/tasks/check_packages.yaml` передаёт
`check_keyword: "{{ item.check_keyword | default(True) }}"`. Тесты —
`tests/test_portage_state.py` (новая ветка + default).

### D3. Wiring: `play.yaml` + `include_role` после стартового шага; guard — группа `mcp_gentoo`

- `play.yaml` — единственный универсальный плейбук (ai не покрыт `deploy-*.yaml`);
  решение оператора.
- `include_role` в секции tasks (не `roles:`) — сохраняет «стартовый шаг проверки
  пакетов первым» (секция `roles:` отработала бы до tasks).
- Guard — inventory-группа `[mcp_gentoo]` (spc, ai), а не наличие токена в vault:
  play.yaml остаётся без vault-зависимости на уровне плейбука (требование spec
  `system/package-manifest` не трогаем), группа видна в inventory и расширяема
  (gate/eee-linux — после bootstrap+токена).
- Vault роль загружает сама: `include_vars: "{{ playbook_dir }}/vars/vault.yaml"`
  в первой задаче роли (только когда роль реально выполняется) + assert наличия
  `mcp_gentoo[inventory_hostname]` (defense in depth: хост в группе без токена →
  внятное падение, не рендер конфига с пустым токеном).
- *Альтернатива*: play-level `vars_files: vars/vault.yaml` — ломает «плейбук
  SHALL NOT требовать vault-переменных» и потребовала бы MODIFIED дельты
  package-manifest; отклонено.

### D4. Шаблон конфига: полная копия актуального example, два шаблонизируемых поля

`roles/mcp-gentoo/templates/etc/portage/mcp-gentoo.toml.j2` — посекционно копия
`deployment/config.example.toml` (все 52 ключа; строгая валидация не допускает
фрагментов). Шаблонизируются только:

- `[server].host` = `{{ mcp_gentoo_server_host }}` — default роли `internal_0`
  (имя LAN-интерфейса; для хостов без `internal_0` переопределяется в host_vars);
- `[server].token` = `{{ mcp_gentoo[inventory_hostname] }}` (vault).

Остальные значения — как в example (= фактический прод на обоих хостах). Режим
`0600` (как fperms ebuild'а; токен — секрет). Комментарий-шапка шаблона — ссылка
на источник (example из пакета) и правило синхронизации при обновлении пакета.

Согласованность с версией пакета: обновление mcp-gentoo с новыми ключами требует
правки шаблона в той же операции (обновление пакета и так идёт через LLM/MCP —
одна операция, два места правки: пакет + шаблон). Зафиксировано в spec
(«Шаблон конфига согласован с версией пакета») и README роли.

CONFIG_PROTECT: файл пакетный; Ansible-рендер = «admin-modified» → при upgrade'ах
emerge сохранит наш файл и создаст `.cfg-####` (ebuild это предусматривал). Шум
терпим; следующий прогон роли нормализует файл.

### D5. Проверка пакета внутри роли — из `packages` defaults роли

Запись `app-admin/mcp-gentoo` (пин `=app-admin/mcp-gentoo-9999`,
`check_keyword: false`, USE `usb smartctl btrfs` — требование оператора:
usb+smartctl всем, btrfs где есть btrfs; root-fs обоих хостов — btrfs) живёт в
голом `packages` defaults роли — зависимость роли по конвенции трёхслойного
манифеста (spec `system/package-manifest`, сценарий «Зависимость роли»;
TODO.md: ролевой `packages` проверяется внутри роли, на старте play.yaml не
виден; `host_packages` — мелкие инструменты хоста, не требующие настройки).
Проверка — паттерн D4 change'а package-manifest: `set_fact:
packages_to_check = packages` (разрешается в контексте ЭТОЙ роли; затем include
без `vars:` — иначе затенение defaults), общие check-задачи `check_packages`.
Теги задач проверки — `mcp_gentoo` (самостоятельность прогона под этим тегом);
стартовый шаг `packages` проверяет union host+group и ролевые зависимости не
видит.

Assert «запись манифеста существует» не нужен: defaults статичны — хост не может
быть без записи; пустая выборка означала бы правку самой роли (видна в review).

*История решения:* первоначальная редакция D5 размещала запись в `host_packages`
host_vars/spc|ai (аргументы: per-host USE «btrfs где есть btrfs» + assert
наличия записи — пустая per-host выборка должна падать внятно). На контрольной
точке 5.3 оператор указал на конвенцию трёх независимых слоёв — запись
перенесена в defaults роли. Следствия: per-host USE-нюанс снят (записи spc/ai
идентичны; при появлении хоста без btrfs — отдельное решение), дубли для
будущих gate/eee-linux не плодятся, роль проще (фильтр + assert не нужны),
стартовый шаг play.yaml остаётся про host/group-инструменты.

### D6. Сервис: systemd enabled+started, handler restart

По образцу `roles/journald`/`roles/ntp`: `systemd: name=mcp-gentoo enabled=yes
state=started`; template-задача нотификает handler `systemctl restart mcp-gentoo`.
Обе задачи check-mode-safe — роль целиком проходит под `--check` (временное
правило периода переделки).

### D7. Контрольная точка оператора (правило workflow этого change'а)

После полного создания роли и встраивания в ansible (плюс unit-тесты и
`--check`-прогон) — **остановиться и позвать оператора на просмотр**: показать
код роли, diff и вывод проверки. Не начинать apply, не чинить пакеты через MCP
и не тем более трогать gate/eee-linux до явной реакции оператора. Это процессная
граница выполнения change'а (в tasks.md), а не требование к системе — в spec не
выносится. Вписывается в общий workflow AGENTS.md (check-first, разрешение на
apply) как явный review-gate между «построили» и «применили».

## Risks / Trade-offs

- [Шаблон отстаёт от пакета: новый обязательный ключ → сервис не стартует] →
  требование в spec + README роли; обновление пакета выполняется LLM, который в
  той же операции обновляет шаблон; check-прогон после apply это вскрыл бы сразу.
- [Починка USE на ai через emerge невозможна без repos.conf (осиротел)] →
  предварительно чинится через инструменты репозиториев MCP (или вручную) —
  отдельный шаг внутри «починки через MCP», вне роли; отмечено в tasks.
- [USE-дрейф на spc/ai есть уже сейчас: новый check сразу роняет прогон] →
  это штатная ситуация workflow (check упал → LLM починил → check ок); в период
  переделки починка = мутация хостов, требует явного разрешения оператора.
- [.cfg-#### шум при upgrade'ах пакета (CONFIG_PROTECT)] → терпимо; рендер роли
  нормализует файл; отмечено в README.
- [include_vars vault в роли кладёт все секреты в scope play хоста] → та же
  экспозиция, что у всех `deploy-*.yaml` (vars_files vault); принято.
- [Хост в группе, но без токена в vault] → assert токена роняет прогон с явной
  ошибкой (осознанный defense in depth, D3).
- [Ротация токена рассинхронизирует opencode.json] → вне scope; README роли
  напоминает о ручной синхронизации.

## Migration Plan

1. Repo-изменения (роль, модуль+тесты, inventory, play.yaml) —
   без прогонов на хосты, кроме read-only.
2. `python3 -m unittest discover -s tests -v` — зелёные.
3. Read-only верификация: `ansible-playbook play.yaml --check --diff --limit spc,ai
   --tags mcp_gentoo` и `--tags packages`. Ожидаемый результат: падение на
   проверке пакета с читаемым USE-дрейфом (spc: `smartctl`; ai: `usb, smartctl,
   btrfs`) — доказательство, что детектор работает. Для показа оператору полного
   шаблона — локальный рендер (`ansible localhost -m template` с demo-переменными)
   либо `--start-at-task` после чинки (после разрешения оператора).
4. **Контрольная точка (D7): стоп, вызвать оператора, показать результат.**
5. (После реакции оператора и снятия временного правила/с разрешения) починка
   пакетов через MCP: на ai сначала repos.conf (инструменты MCP), затем
   emerge с USE `usb smartctl btrfs`; повторный `--check` — чисто; apply роли
   точечно `--limit spc,ai --tags mcp_gentoo`.
6. Rollback: изменения аддитивны; `git revert` + повторный apply роли возвращает
   предыдущий конфиг; пакет и сервис при этом не затрагиваются (роль их не
   ставит/не удаляет).

## Open Questions

- Пин версии в записи манифеста: `=app-admin/mcp-gentoo-9999` vs голое имя —
  проверить read-only поведение `vdb.match` для `=`-атома на хосте; фолбэк —
  голое имя (версия и так видна в отчёте модуля, в оверлее единственный ebuild).
- Последовательность bootstrap gate/eee-linux (TODO, открытый вопрос) — отдельный
  будущий change.
- Автодетект live-ebuild в `portage_state` (вместо явного `check_keyword`) —
  возможное будущее упрощение манифеста; сейчас не нужно.