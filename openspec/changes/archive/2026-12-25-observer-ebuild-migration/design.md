# Design

## Context

Мотивация — в proposal.md (Why). Кратко о состоянии, которое формирует дизайн:

- Роль `roles/observer` сейчас: git clone `github.com/Sheridan/observer` в `/opt/observer`, пользователь `observer` через `system_user` (группы `root`, `portage`, `systemd-journal`, shell `/bin/false`), юнит через `systemd_unit` в `/etc/systemd/system/observer.service` с `ExecStart=/usr/bin/python3 -u /opt/observer/observer.py`, манифест — 4 dev-python пакета, 23 шаблона в формате `{$var}` / `{include ...}`.
- Апстрим переписан: пакет `src/observer` (корневого `observer.py` больше нет), Jinja2-шаблоны с fallback-цепочкой, telegram-пул токенов с батчингом, конфиг без ключа `positions_file` (позиции logfile → `<storage_folder>/input_logfile.yaml`).
- Оверлей babylon_5 даёт `app-admin/observer-9999` (live, git-r3, `KEYWORDS=""`, python3.14, `acct-user/observer` + `acct-group/observer` в RDEPEND/BDEPEND, USE `systemd` по умолчанию через `profiles/package.use` оверлея), `acct-user/observer` + `acct-group/observer` (динамические id, `/sbin/nologin`, группы `observer` + `systemd-journal`), пакетный юнит `/usr/lib/systemd/system/observer.service` (`User/Group=observer`, `Restart=on-failure`, не включается автоматически), конфиг-заглушку 0640 `observer:observer` и 4 Jinja2-шаблона.
- Ограничения репозитория (AGENTS.md): пакеты ставит только mcp-gentoo (правило 1), apply — только после check-first и с явного разрешения оператора (правила 2, 3), точечно `--limit <хост> --tags <роль>` (правило 4), конфиги хоста — только через repo (правило 6). Секреты — vault; `vars/telegram.yaml` уже определяет `telegram.bots.logger.token`, `telegram.bots.alerter.token`, `telegram.chats.log.id` (источники — `telegram_secrets.*` в vault).
- Прецедент live-ebuild из babylon_5 в repo — роль `mcp-gentoo`: манифест `=app-admin/mcp-gentoo-9999` + `check_keyword: false` + `use.enabled`, юнит ставит пакет, роль делает enabled+started, конфиг-рендер под `no_log`, bootstrap — вне Ansible.
- Хосты скоупа: spc (`deploy-linux-workstations.yaml`), gate (`deploy-gate.yaml`), ai (новый хост, разведён вне ansible; `deploy-ai.yaml` — узкий плейбук kernel+grub2, роли observer не содержит, `vars_files` не объявляет). `network` для правила `interface_status` определён in `host_vars/<host>/network.yaml` — есть на всех трёх.

## Goals / Non-Goals

**Goals:**

- Роль observer — read-only детектор drift по пакету `app-admin/observer` и единственная точка repo-правления его конфигом/шаблонами/юнит-состоянием.
- Безопасная трёхшаговая миграция spc, gate, ai со сносом legacy (пользователь с root-группой, `/opt/observer`, юнит-заместитель в `/etc`) до установки пакета.
- Сохранение облика уведомлений (footer с timestamp+host) и всех действующих правил доставки.
- Секреты: токены только из vault, рендер под `no_log`, права 0640.

**Non-Goals:**

- Пер-таргетная маршрутизация ботов (в апстриме нет per-target токенов — потребовало бы доработки observer, это отдельный разговор).
- Правило `new_session` (шаблон есть в пакете, записи правила в нашем конфиге нет — заводится отдельным делом при желании).
- Миграция cephos-*, eee-linux, dlb, spc-qemu-br (подхватят ту же процедуру при будущих прогонах плей; guard'ы безопасны).
- Тюнинг батчинга (`flush_interval`/`retry_timeout`/`separator` — дефолты апстрима).
- Портage-конфиг хостов (repos.conf, accept_keywords) — домен MCP, не Ansible.

## Decisions

### D1. Установка — только ebuild из оверлея; роль не инсталлирует

Роль проверяет манифест и рендерит конфиг/шаблоны; установка и пересборка — mcp-gentoo с разрешения оператора (правило 1, spec `system/package-manifest`). Альтернатива «оставить git clone» отклонена: апстрим реструктурирован, `observer.py` в корне исчез — clone теперь не просто некрасив, а сломан. Альтернатива «ставить overlay-пакет из ebuild-исходников роли» отклонена ранее для portage-роли (merged-vars-removal, D6) — установка overlay-пакетов перешла в зону MCP/bootstrap.

### D2. Манифест — `=app-admin/observer-9999`, `check_keyword: false`, USE `systemd`

Полный образец — запись mcp-gentoo. `check_keyword: false` обязателен: у live-ebuild `KEYWORDS=""`, keyword-сверка дала бы ложный drift. Assert USE `systemd` в манифесте (а не в задачах сервиса) — ранний читаемый drift: без флага нет юнита и journal-биндингов, и сервисная задача упала бы непонятно. Четыре dev-python-записи манифеста удаляются — все зависимости тянет ebuild.

### D3. Миграционный снос — в основном теге `observer`, до manifest-check, guard по shell

Порядок задач роли: (1) probe `getent passwd observer` (задача с `check_mode: false` — read-only команда, в `--check` иначе просто пропустилась и guard был бы невидим в check-отчёте); (2) cleanup-задачи под guard'ом «shell == /bin/false»: stop+disable сервиса → `file: absent` юнита → daemon-reload → `user: absent` → `group: absent` → `file: absent` `/opt/observer` → `file: absent` `/var/lib/observer`; (3) manifest-check; (4+) рендер, шаблоны, purge `.tpl`, enabled+started.

Почему в основном теге, а не отдельным `observer_legacy`: отдельный тег можно забыть — тогда старый пользователь с root-группой переживёт emerge (`acct-user` существующего пользователя не трогает: eclass печатает «Not touching existing user»), и состояние молча останется неверным. В основном теге забыть cleanup невозможно; первый apply на legacy-хосте закономерно краснеет на manifest-check («пакет не установлен») — это документированный сигнал идти на bootstrap, а не ошибка. На повторных прогонах и свежих хостах guard делает снос no-op; пользователь acct-user (`/sbin/nologin`) под guard не попадает.

Альтернатива «ручной snos до apply» отклонена: неидемотично, вне репо, расходится с правилом 6.

### D4. Пользователь удаляется до emerge, `/var/lib/observer` затирается

`acct-user` не пересоздаёт и не чинит существующего пользователя — значит, единственный способ получить корректного observer (динамический id, `/sbin/nologin`, группы `observer`+`systemd-journal`, без root/portage) — удалить старого до установки пакета (решение оператора). `userdel` без `remove` (домашнего каталога у старого пользователя не было — `system_user` ставил `create_home: False`; `/var/lib/observer` создавала роль) → `groupdel` → стирание содержимого. Старый session state несовместим с новым форматом (рефакторинг messagebuffer), позиции жили в `/tmp/observer.positions` — стирать не жаль. Пакет recre-ит каталог: `keepdir /var/lib/observer/storage` + `fowners observer:observer` при merge.

**Обновление (решение оператора 2026-12-24):** целевой набор групп дополнен `portage` — не через ebuild `acct-user`, а задачей роли (`observer_extra_groups`, `append: yes`, идемпотентна): пользователя при merge создаёт пакет и существующих не трогает, поэтому дополнительные группы — зона Ansible (правило 6). `portage` функционально нужен logfile-правилам: `/var/log/emerge*.log` — `portage:portage` 660. Членство в `root` по-прежнему не восстанавливается.

### D5. Юнит — пакетный; роль только enabled+started; `/etc`-заместитель под снос

Приоритет systemd: `/etc` > `/usr/lib` — живой старый юнит затенил бы новый, поэтому его удаление входит в снос (D3), а не остаётся «на потом». Роль не создаёт юнит (никакого `systemd_unit`): дубль = рассинхрон. Enabled+started — задачи `systemd` модуля по образцу mcp-gentoo; handler restart при смене конфига (существующий `handlers/main.yaml` переиспользуется).

### D6. Конфиг — пул токенов, 0640, `no_log`, новая схема

`output.telegram.tokens: [logger, alerter]` — round-robin пул; per-target токенов в апстриме нет, чат один (`log`), поэтому пул — единственная рабочая раскладка для двух ботов (решение оператора: «оба будут в конфиге»). `storage_folder: /var/lib/observer/storage` (пакетный keepdir), `templates_path: /etc/observer/templates`. Ключ `positions_file` и переменная `observer_positions_file` — удаление (ключа в апстриме нет). Блок proxy — удаление: переменная `observer_proxy` не определена нигде в repo (мёртвый код), а новая схема требует `enabled`/`user`/`pass` — заводить их под несуществующую потребность не нужно. Правило `interface_status` (loop по `network`) и fragments `observer_journald(_extra)` / `observer_logfile` / `observer_grafana` — без изменений.

Права 0640 + группа `observer` — по образцу пакета: в файле токены; старый ролевой 0644 — дефект, не наследуем. Задача template — `no_log: yes` (прецедент: `/etc/portage/mcp-gentoo.toml` в роли mcp-gentoo), иначе `--check --diff` печатает токены в вывод.

**Обновление (решение оператора 2026-12-24, уточнено в тот же день):** telegram-клиент не запирать на IPv4. Мотив: на spc в окно сетевых сбоев 2026-12-24 IPv4-only процесс (`ipv4: yes` запирал gai на AF_INET) не доставлял в `api.telegram.org`. Изначально в шаблон поставлен `ipv4: no`; апстрим затем **упразднил опцию `ipv4` целиком** (change `preferred-ip-protocol`, 2026-12-24): `preferred_protocol` (default `ipv6`) — A и AAAA резолвятся вместе, предпочтительное семейство диалится первым, второе — fallback при неудаче; наличие ключа `ipv4` роняет startup с ValueError. Ключ из шаблона удалён — дефолтное поведение соответствует намерению оператора (IPv6 первым, IPv4 fallback).

### D7. Шаблоны — синтаксическая конвертация 1:1, свой footer, purge `.tpl`

Конвертация механическая: `{$x}` → `{{ x }}`, `{include default_footer}` → `{% include "default_footer" %}`, `timestamp` — теперь datetime (`timestamp.strftime('%Y.%m.%d %H:%M:%S')` в template, как в апстримных примерах). Имена capture-групп меняются только вместе с regex-ами правил — а правила не меняются, значит имена полей событий те же.

Роль хранит свой `default_footer.j2` (старый облик: `🕰 <b>{{ timestamp.strftime(...) }}</b>` + `💻 <code>{{ host }}</code>`), перекрывая пакетный минимальный `▶◀` — механизм тот же, что для config.yaml (CONFIG_PROTECT: отредактированный/замещённый файл при обновлении пакета portage не подменяет молча). Альтернатива «принять пакетный footer и рендерить хост/время в каждом правиле» отклонена оператором: 21 шаблон правился бы содержательно, облик менялся бы.

`default.tpl` и `timestamp.tpl` не конвертируются и удаляются из роли: пакетные `default.j2` / `default_header.j2` покрывают глобальный fallback (новый `default.j2` сам рендерит timestamp и `_all_`). На хостах старые `.tpl`-файлы сносятся безусловно (задача find+absent по `*.tpl` в `/etc/observer/templates/`) — они невидимы новому formatter'у, но мусор; безусловно, а не под guard'ом, чтобы пережить частичную миграцию.

### D8. ai — роль в `deploy-ai.yaml` + vars_files

`deploy-ai.yaml` — намеренно узкий плейбук (kernel+grub2, хост разведён вне ansible, в агрегаты не включается — см. шапку плейбука). Добавление `- { role: observer, tags: observer }` и `vars_files: [vars/vault.yaml, vars/telegram.yaml]` — точечная доставка по правилу 4 без тяги серверных ролей. `network` на ai уже есть (`host_vars/ai/network.yaml`), `observer_journald`/`observer_logfile` придут из group_vars (ai входит в `gentoo`).

## Risks / Trade-offs

- [Даун observer на время миграции (между сносом и полным apply)] → окно минимально и по-хостово: снос → bootstrap → apply одним заходом с разрешения оператора; сервис нетяжёлый (алерты), потеря уведомлений на минуты/часы приемлема; фиксируется в отчёте оператору до apply.
- [Первый apply «красный» (manifest-check до bootstrap) может выглясть как провал] → это документированный сигнал ранбука (D3); guard'ы идемпотентны, повторный прогон после bootstrap зелёный; в tasks проговорено явно.
- [Снятие членства observer в группах root/portage может что-то сломать] → в repo ничего не ссылается на эти группы для observer; доступ к журналу сохраняется через `systemd-journal` (есть у acct-user); root-членство — легаси `system_user`, решение оператора «пусть создастся нужный». Если что-то зависело — всплывёт на верификации после миграции (правило interface_status/new_session-событий, чтение journal). **Сбылось на верификации spc (2026-12-24):** logfile-правила emerge читали `/var/log/emerge*.log` (`portage:portage` 660) — без группы portage пользователь observer получал Permission denied-шторм (~1200 строк/мин). Решено: portage — функциональное членство через задачу роли (`observer_extra_groups`, решение оператора 2026-12-24, см. D4); root-членство не восстановлено.
- [CONFIG_PROTECT-шум при будущих обновлениях пакета: `/etc/observer/config.yaml` и `default_footer.j2` отличаются от пакетных → portage может оставлять `.cfg`-хвосты] → поведение задокументировано в spec `observer-packaging` оверлея («сообщает об изменении, файл остаётся»); роль перерендерит конфиг на следующем apply; хвосты — косметика, чистятся вручную при необходимости.
- [Live-ebuild: апстрим-дрейф требует пересборки и рестарта] → пересборка — домен mcp-gentoo/smart-live-rebuild (вне scope роли); рестарт сервиса после пересборки — часть того же процесса, не ролевой.
- [`userdel` падает при живых процессах пользователя] → порядок задач: stop+disable сервиса прежде всего; systemd-модуль в check-mode безопасен.
- [Probe-задача getent в `--check` пропускается модулем command по умолчанию] → `check_mode: false` на probe (команда read-only, в check-режиме безопасна и нужна для видимости guard'а в отчёте).

## Migration Plan

На каждый хост (порядок: spc → gate → ai; ai — без legacy-сноса, но тот же трёхшаговый цикл):

1. **Предпроверка (read-only):** оверлей babylon_5 в `/etc/portage/repos.conf` хоста (домен MCP; если нет — сначала через mcp-gentoo/`eselect repository add`).
2. **Check-first:** `ansible-playbook <плей хоста> --limit <хост> --tags observer --check --diff` → доклад диффов оператору (cleanup-задачи видны благодаря `check_mode: false` на probe).
3. **Явное разрешение → apply №1:** снос legacy отработает; прогон краснеет на manifest-check — ожидаемо (bootstrap ещё не сделан). На ai: cleanup-задачи пропускаются, красный manifest-check сразу.
4. **Bootstrap через mcp-gentoo (с разрешения оператора, правило 1):** `=app-admin/observer **` в `/etc/portage/package.accept_keywords` (если нет) → `emerge =app-admin/observer-9999` (USE `systemd` — по умолчанию из `profiles/package.use` оверлея; сверить в выводе транзакции). `acct-user`/`acct-group` создадут пользователя/группу, пакет поставит юнит/конфиг-заглушку/шаблоны, `fowners` починит `/var/lib/observer`.
5. **Check-first повторно:** `--check --diff` → зелёный manifest-check, диффы только по конфигу/шаблонам/сервису.
6. **Явное разрешение → apply №2 (полный):** рендер конфига (no_log), `.j2`-шаблоны, purge `.tpl`, enabled+started.
7. **Верификация:** `systemctl status observer` (active, юнит из `/usr/lib/systemd/system/`); liveness-сообщение в telegram-чате `log` при старте (апстрим шлёт его на все target'ы — готовый sinal жизни); `id observer` (shell `/sbin/nologin`, группы `observer systemd-journal`, БЕЗ root/portage); `ls /etc/observer/templates/` (нет `.tpl`, есть `default_footer.j2` роли); права конфига 0640; `journalctl -u observer` без ошибок.
8. Переход к следующему хосту.

**Rollback:** предпочтителен forward-fix (миграция идемпотентна, прогон можно повторять в любой точке). Полный откат — `git revert` коммита change'а и прогон старой роли (она самодостаточна: пересоздаст пользователя, склонирует repo, вернёт свой юнит); на хостах с уже установленным пакетом старый юнит снова станет активным (пакетный юнит из `/usr/lib` затеняется `/etc`-заместителем — конфликт не возникает, но и мусора не остаётся: старый снос всё удалил, а `/etc`-юнит вернётся clone'ом роли).

## Open Questions

- Нужно ли правило `new_session` (уведомления о новых сессиях)? Шаблон `telegram/new_session.j2` пакет уже поставляет; запись правила — один фрагмент в `observer_journald`. Отложено: не блокирует миграцию.
- Тюнинг батчинга telegram (`flush_interval`/`retry_timeout`/`separator`) под домашние реалии — после накопления эксплуатации, дефолты апстрима (40s/30s/➿) разумны на старте.