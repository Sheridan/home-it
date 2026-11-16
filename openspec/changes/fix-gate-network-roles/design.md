# Design

## Context

Мотивация и перечень дефектов — в `proposal.md`. Текущее состояние: три роли (`dhcp`, `bind`, `firewall`) применяются к хосту `gate` через `deploy-gate.yaml`; роль `firewall` также включена в `deploy-linux-servers.yaml` (хосты `servers_linux` — только `internal_*` интерфейсы), в `deploy-iot.yaml` и `deploy-linux-workstations.yaml` закомментирована. Данные сети вынесены в `vars/network.yaml` и lookup `ship`; параметры файрвола — `host_vars/<host>/firewall.yaml`, сервисы — `vars/network_services.yaml`. Шаблоны массово обходят весь inventory через `query('inventory_hostnames', 'all')`.

## Goals / Non-Goals

**Goals:**
- Устранить дыры безопасности (loopback-доступ из LAN, сквозной гостевой IPv6) и дефекты корректности (preference 255, пустой prefix6-пул, hardcode include зоны).
- Сделать загрузку nftables атомарной, а скрипты маршрутизации — идемпотентными.
- Сделать роль `firewall` применимой к хостам без `external_*` интерфейсов.

**Non-Goals:**
- DNSSEC/TSIG для внешних зон, переезд на Kea, перестройка гостевой VLAN-сегментации (гости остаются в общей подсети).
- Переход на `nft -f` с явным `delete table`/`add table` — текущая структура с `flush ruleset` сохраняется.
- Обратные IPv6-зоны (nibble-arpa) — вне рамок этого изменения.

## Decisions

1. **Атомарный reload.** `reload()` в `firewall-manager.sh` = просто `load()`: сам файл начинается с `flush ruleset`, а `nft -f` (nftables ≥0.9.9) загружает файл одной батчевой транзакцией. `ExecStartPre=... check` (`nft -cf`) остаётся. В обработчике роли проверку делать через `failed_when: false`, признавать успех по коду возврата, stderr — только предупреждение с явным `assert`/выводом (текущая проверка «stderr пуст» молча блокирует reload). Альтернатива — swap таблиц — отклонена: батчевая загрузка уже даёт атомарность.

2. **Loopback-защита.** Безусловные acceptы `internal → 127.0.0.1/8` и `::1/128` в `lo_rules` заменяются на точечные: accept только `meta l4proto {tcp, udp} th dport <tor.transparent порт>` c loopback-назначением (это нужно DNAT-пути гостей в Tor); после них активируются закомментированные сейчас drop-правила «loopback не из loopback». `net.ipv4.conf.*.route_localnet` остаётся 1 (нужен DNAT на 127.0.0.1). Альтернатива — DNAT на dedicated loopback (loopaddrs) — отклонена как избыточная для домашней сети.

3. **Гостевой IPv6.** Включается закомментированная таблица `ip6 nat`: весь `tcp/udp`-трафик гостей (v6) DNAT-ится на `[::1]:<tor.transparent>`; в forward accept для гостей сужается до DNAT-нулевых адресов и порта прозрачного прокси (по аналогии с v4-lo_rules). ICMPv4/ICMPv6 гостей остаётся разрешённым через общий `icmp_rules` (осознанное допущение, rate-limit сохраняется). Альтернатива — полное отключение гостевого IPv6 — оставлена как фолбэк, если Tor TransPort по v6 не подтвердится на живом гейте.

4. **Универсальность роли firewall.** В `nftables.rules.j2` gate-специфичные блоки (`to_provider_*`, `mangle`, `ip nat`, провайдерские MSS-clamp, `rt mtu`) оборачиваются в `{% if external_interfaces | length %}`; `| first` по внешним интерфейсам не вызывается вовсе. Цепочки `input`/`forward`/`to_self` строятся на всех хостах. В `deploy-linux-servers.yaml` роль остаётся. Альтернатива — убрать роль из не-gate плейбуков — отклонена: host-level input-политика серверам нужна.

5. **bind: конфиг без surprises.** Зона `cephos.live` ликвидирована (подтверждено пользователем) и не переносится в данные: hardcode-include `cephos.live.zones.include` из шаблона удаляется, остатки старой зоны `/etc/bind/pri/cephos.live*` на гейте удаляются. Роль берёт на себя обеспечение `rndc.key` (генерация `rndc-confgen` при отсутствии) и файла hint-зоны (`/var/bind/root.cache` — либо управляемый ролью файл, либо перевод zone-блока на поставляемый пакетом `named.ca` — решается на этапе apply по факту на живом гейте). `pri/localhost.zone` также генерируется ролью. Генерация zones.include и zone-файлов перестаёт зависеть от `when: zone_hosts.changed` — рендер всегда; serial остаётся `ansible_date_time.epoch` (монотонность важнее, чем редкие ложные notify вторичным NS). Альтернатива — serial от хэша контента — отклонена: хэш не монотонен (RFC 1982), вторичные NS могут пропустить обновление.

6. **PTR-зона внутренней IPv4-подсети.** Реализуется по шаблону прямой зоны: `arpa.local.zone.j2` (сейчас пустой) наполняется PTR-записями по тому же обходу инвентаря, что и `domain.local.zone.hosts.j2`; в `zones.include` добавляется зона `{{ networks.home.subnet.ipv4.reverse }}` (10.in-addr.arpa). IPv6 PTR — отложено.

7. **dhcp.**
   - `option dhcp6.preference 255` → `254` (255 по RFC 8415 = «не использовать сервер»; комментарий в шаблоне подтверждает намерение «наивысший приоритет»).
   - `option domain-name-servers`/`time-servers` в dhcpd4.conf → IP (`networks.home.gateway.ipv4.ip`), FQDN убран: dhcpd резолвит имена при старте и падает, если named ещё не готов (boot-order не гарантирован).
   - `prefix6 X X / 64` (пустой пул) → два различных границы внутри `delegated` /48, не пересекающиеся с home-`/64` (`:1::`) и slaac-`/64` (`:1024::`); конкретные границы — открытый вопрос, фиксированные в `vars/network.yaml` как `delegated.pool.first/last`.
   - Юнитам `dhcpd@.service` добавляются `Restart=on-failure`, `RestartSec`, и hardened-параметры по образцу `radvd.service` ( leases в `/var/lib/dhcp` не конфликтуют).

8. **Общие guards обхода инвентаря.** Во всех шаблонах (`dhcpd*.conf`, `domain.local.zone.hosts`, `hosts.define`) итерации по `hostvars[h].network` сопровождаются проверками `network is defined`, наличием версии IP и не-`dynamic` (единый Jinja-паттерн `is defined and ... != 'dynamic'`, как уже сделано в bind). Альтернатива — вынести вVars-плагин/фильтр — отклонена: в репозитории уже 4+ места с таким шаблоном, проще привести к единой форме на месте.

9. **Скрипты.**
   - `route-tables-reload.sh`: перед `ip rule add` — `ip rule del ... 2>/dev/null || true`; маршруты через `ip route replace`. Идемпотентно при повторных запусках.
   - `provider_change.sh`: next-hop/туннельные адреса шаблонизуются из `networks.kis.gateway`, `networks.rt`, `networks.henet.tunnel` вместо литералов.
   - `firewall-mon.sh`: sed с `.+?` (ERE не поддерживает ленивые квантификаторы) переписывается на `awk`/`grep -E` без ленивости; утилита остаётся отладочной.
   - `firewall-blackhole.sh.j2` — удалить (мёртвый, ссылки на несуществующие функции, никуда не устанавливается).
   - `firewall.all_to_internet` в `group_vars/all/all.yaml` — удалить (никем не используется; реализация «дефолтного сервиса для всех» — отдельное решение с изменением поведения).

## Risks / Trade-offs

- Сужение loopback-acceptов может сломать Tor-прозрачность, если список портов неполон → проверить живым тестом с гостевого клиента до/после; при проблеме — временно вернуть accept с логом.
- Блокировка прямого гостевого IPv6 сломает приложения гостей, использующие v6 напрямую → осознанное ужесточение; при непригодности Tor-через-v6 — отключить гостевой IPv6 целиком на radvd/DHCPv6 (фолбэк из решения 3).
- `nft -f`-батч при ошибке оставляет старые правила — поведение лучше текущего, но `ExecStartPre check` уже был; риск отката минимален.
- Epoch-serial при каждом деплое шлёт notify вторичным NS sheridan-home.ru (лишние AXFR раз в деплой) — принято в пользу монотонности.
- Включение DNAT-таблицы `ip6 nat` — новый код на живом гейте; откат — закомментировать обратно (одна правка шаблона).

## Migration Plan

1. Прогнать `deploy-gate.yaml` с `--check --diff` по тегам `firewall, bind, dhcp`; проверить `nft --check -f`, `named-checkconf`, `dhcpd -4 -t`/`-6 -t`, `radvd --configtest`.
2. Применить firewall (атомарная загрузка), затем bind и dhcp; после каждого — smoke-тесты: рекурсия из LAN, AXFR со вторичного NS, lease v4/v6, гостевой Tor-выход, отсутствие доступа к `127.0.0.1:3000` из LAN, блокировка произвольного гостевого v6.
3. Откат — `git revert` правок ролей + повторный deploy (rules-файл на диске — тоже точка восстановления: `firewall-manager.sh load`).

## Open Questions

- Точные границы пула `prefix6` внутри `delegated /48` (не пересекаются ли уже делегированные подсетям микротик-роутерами префиксы) — инвентаризация живых lease/PD перед фиксацией `vars/network.yaml`.
- Нужен ли IPv6-PTR — после появления гостевого/устройственного v6-мусора в логах.
