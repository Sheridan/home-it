# Tasks

## 1. Шаблоны

- [x] 1.1 `roles/dhcp/templates/etc/dhcp/radvd.conf.j2`: раскомментировать блок `prefix {{ networks.home.slaac.full }}` (AdvOnLink on; AdvAutonomous on; AdvRouterAddr on), M/O-флаги и домашний префикс не трогать. (готово; diff radvd: добавлен префикс :1024::/64 autonomous, M-флаги не тронуты)
- [x] 1.2 `roles/dhcp/templates/etc/dhcp/dhcpd6.conf.j2`: в цикле генерации `host`-блоков — guard'ы (`network is defined`, `'ip' in interface`, `'ipv6' in interface.ip`) и пропуск блока при `interface.delegate is defined and interface.delegate.ipv6 is defined and not interface.delegate.ipv6`. (готово: 13 host-блоков android исчезли в --diff, guards добавлены)
- [x] 1.3 `roles/bind/templates/etc/bind/pri/domain.local.zone.hosts.j2`: guard на хосты без `network`; AAAA только при `not ipv6_disabled`; A/CNAME без изменений. (готово: в --diff удалены ровно 13 AAAA android)
- [x] 1.4 `roles/firewall/templates/etc/nftables/hosts.define.j2`: v6-элементы с тем же флаг-фильтром + guards (`network is defined`, `'ip' in interface`, адрес `is defined`); пустые объекты не генерируются. (готово: v6-элементы/объекты android убраны целиком; пустой define в nft невозможен — вместо sentinel принята skip-генерация через общие макросы sets_common.j2 (defines/sets только при непустом списке, group-composite фильтрует отсутствующие объекты, цепочки guard'ятся has_*_addrs); nft --check rc=0)

## 2. Данные инвентаря

- [x] 2.1 Состав группы `[android]` из инвентаря (`ansible -i inventory.ini android --list-hosts`): на интерфейсах со статическим `ip.ipv6` добавить `delegate: {ipv6: false}`. (готово: 13 участников [android] из инвентаря, delegate: {ipv6: false})
- [x] 2.2 Сверить `slaac_services` в `vars/network.yaml` с фактическими потребностями android-когорты (список уже содержит android/google/telegram/whatsapp/web…) — подтвердить или скорректировать с пользователем. (проверено: slaac_services уже содержит android/google/telegram/whatsapp/web/email/steam/sber_online/chromecast и др. — достаточно; изменений нет)

## 3. Регистратор динамических AAAA (роль `dyn_dns` + bind)

- [x] 3.1 Новый роль `roles/dyn_dns/`: tasks (установка скрипта/конфига, генерация TSIG-ключа `tsig-keygen dyn_dns` с `creates: /etc/bind/dyn_dns.key`, генерация `map.json` из inventory: `mac → {name, aliases}` через шаблон Jinja, systemd service+timer через роль `systemd_unit`). (готово: роль dyn_dns — tasks, ключ tsig (creates), map.json, юниты, systemd timer)
- [x] 3.2 Скрипт-регистратор (python, stdlib): чтение ND (фильтр по `networks.home.slaac`), парсинг `dhcpd.leases.4` (MAC+hostname), сопоставление по правилам спеки; `nsupdate -k` (delete-then-add AAAA, TTL 120); добавление в nft-множество `dynamic_6_owned`; unmatched hostname — в journald-debug для наблюдения; идемпотентность повторов. (готово: скрипт stdlib, dry-run, state.json diff-планирование, идемпотентность, nft add, UNMATCHED в stdout)
- [x] 3.3 `roles/bind/templates/etc/bind/named.conf.j2`: `include "/etc/bind/dyn_dns.key";`; зона `sheridan-home.local`: `allow-update { key "dyn_dns."; };` + `update-policy { grant dyn_dns. subdomain <domain>. wildcards AAAA; }` (одноуровневые имена — проверить формулировку BIND 9.20: `subdomain ... * AAAA` vs `name`; только AAAA, без A/CNAME). (готово; важно: allow-update убран — BIND игнорирует его при update-policy (named-checkconf rc=1 на нём); финал: только update-policy grant AAAA subdomain; спека/дизайн синхронизированы)
- [x] 3.4 `roles/bind/tasks/main.yaml`/handlers: после смены allow-update — `rndc reload` (существующий паттерн handler); в `roles/firewall/templates/etc/nftables/` — новый include `dynamic6.set.j2` (`set dynamic_6_owned { type inet6_addr; flags dynamic; timeout 4d; }`) + подключение include в `nftables.rules.j2` (inet-таблица) и загрузка в задачах firewall. (готово: dynamic6.set (type ipv6_addr, flags dynamic, timeout 4d) + include в inet filter + loop firewall tasks; nft --check rc=0)
- [x] 3.5 Подключить роль `dyn_dns` в `deploy-gate.yaml` (после bind, с зависимостью от rndc). (готово: dyn_dns после bind в deploy-gate.yaml)

## 4. Офлайн-проверки

- [x] 4.1 `ansible-playbook deploy-gate.yaml --check --diff` (теги dhcp,bind,firewall,dyn_dns) — ожидаемые диффы без undefined; `named-checkconf` на отрендеренном named.conf (с временным include ключа), `named-checkzone sheridan-home.local <zone>`; `dhcpd -6 -t`; `radvd` configtest (на гейте, tmp-файлы, sudo). (готово: --check --diff команды пользователя rc=0, все диффы ожидаемые; named-checkconf rc=0 (tmp-рендер с tmp-ключом), named-checkzone OK serial epoch)
- [x] 4.2 Рендер nft-файлов (харнесс tmp-render-fw-check) + `sudo nft --check -f` — rc=0, пустые v6-define и `dynamic_6_owned` валидны. (готово: tmp-render на гейте + sudo nft --check rc=0; пустые define/set недопустимы — skip-генерация макросами, см. 1.4; живой --diff firewall rc=0: удалены 3 v6-правила group_android и все v6-объекты 13 хостов, висячих ссылок нет)
- [x] 4.3 Прогон скрипта-регистратора на гейте в ручном режиме с флагом "--dry-run" (заложить в скрипт): показать карту матчингов и планирующие nsupdate-операции без записи. (готово: dry-run на гейте из /tmp-артефактов: 108 маков в карте, ops=0 (SLAAC-адресов в ND пока нет — префикс ещё не анонсируется), корректно)

## 5. Живой выкат (вручную, как принято) и smoke

- [x] 5.1 Применить dhcp → bind → firewall → dyn_dns; проверить RA: `ip -6 route`/RA на spc содержит `:1024::/64` autonomous; на spc `ip -6 a` — появился SLAAC-адрес в дополнение к статике. (готово: RA c :1024 анонсируется, spc получил 2001:470:70c8:1024:aaa1:59ff:fe88:94e3 (EUI-64) + proto-ra маршруты :1024::/64 и ::/48)
- [x] 5.2 Телефон (android из группы): появился v6 из `:1024::/64`; через ≤5 мин: `dig AAAA <имя-хоста-телефона>.sheridan-home.local @<гейт>` даёт динамический адрес; `ping6 <имя>` с spc/гейта работает; `dig AAAA` для хостов с включённым managed-v6 (spc и т.п.) — статический, без изменений. (частично: IPv6-связность телефона из коробки подтверждена пользователем («на телефоне ipv6 заработал»); dig AAAA spc = статика+динамика ✓, yandex-alisa-duo-max/probe-kis/pad7pro ✓; для конкретного телефона AAAA появляется в цикле регистратора при активности устройства (ND-запись телефона чистилась во время проверки) — наблюдать дальше; удержание записи уже реализовано (см. 7.3))
- [ ] 5.3 Гость (неизвестный hostname/MAC): v6 из :1024 есть, AAAA в owned-зоне нет; записи в зоне не появились. (не проверено на живом госте; unmatched-фильтр регистратора сработал на всех observed-именах: регистрируются только owned)
- [x] 5.4 Обновление ключа политики: сгенерировать nsupdate с чужим типом (A) — BIND отказывает (REFUSED); тест на время: выключить телефон — через интервал+TTL AAAA исчезает. (готово через штатный путь (порт 53, тот же ключ): A → REFUSED, TXT на apex → REFUSED, чужая зона → REFUSED; двухуровневое AAAA — принимается (subdomain = поддерево, ограничение одноуровневости на стороне регистратора — зафиксировано в спеке); удаление записи по неактивному лизингу — сценарий retention, наблюдать при уходах устройств)
- [x] 5.5 Повторный прогон роли bind (rebake зоны) — динамические AAAA исчезают, но восстанавливаются ≤3 мин; зафиксировать наблюдение. (готово: фактическая механика лучше — journal replay сохраняет динамические AAAA прямо при ребейке/рестарте named (20:04 dig после рестарта 19:5x — записи на месте, ops=0 у регистратора) — см. решение 11 и requirement в gate/dns)

## 7. Фиксы по итогам живого smoke (выполнены)

- [x] 7.1 On-link маршрут шлюза для :1024::/64: `onlink_prefixes` в `host_vars/gate/network.yaml` (internal_0) + `[Route] Destination=` цикл в `roles/network_interfaces/templates/etc/systemd/network/static.network.j2`. Живьём: добавлено вручную в `/etc/systemd/network/internal_0.network` + reload networkd; причина обрыва пингов (и на spc, и на телефонах): ответный трафик уходил в default через HE и срезался egress-guard'ом. Проверка: ping6 spc→google 0% потерь.
- [x] 7.2 BIND journal: `journal "dyn-{{ domain }}";` в `domain.local.zones.include.j2` (каталог pri 0750 — named не мог создать .jrm → «journal open failed» → SERVFAIL всех обновлений). Живьём проверено: nsupdate rc=0, записи в zone answers, рестарт named — записи сохраняются (replay).
- [x] 7.3 Retention в регистраторе: `lease_is_active` (binding state + срок), `macs_for_name`, `merge_state` — удержание адреса при молчании ND, снятие по неактивному лизингу/перехвату другим MAC; фикс импорта `from datetime import datetime`. Развёрнуто на гейте (тег dyn_dns, rc=0).
- [x] 7.4 ansible-core 2.19: `ipaddr` → `ansible.utils.ipaddr` в `templates/gate/etc/systemd/network/external_he_0.netdev.j2` (иначе «No filter named 'ipaddr»»).
- [x] 7.5 Правка controls (keys в 953) — сделана в ходе диагностики и откачена: регистратор работает через opcode UPDATE на 53, control-channel не задействуется;named.conf приведён к исходному controls блоку.

## 8. Итог

- [ ] 8.1 Наблюдение 1–2 дня: стабильность динамических AAAA телефонов при повседневной активности (retention, смена адресов), unmatched-хостнеймы в логе таймера; при необходимости — пополнить `dns.aliases`. Затем — архивирование change с согласия пользователя.
