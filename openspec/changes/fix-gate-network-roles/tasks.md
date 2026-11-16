# Tasks

## 1. Предварительная инвентаризация живого гейта

- [x] 1.1 Проверить существование файлов, на которые ссылается `named.conf`, но которые не генерирует роль: `/etc/bind/rndc.key`, `/var/bind/root.cache`, `/etc/bind/pri/localhost.zone` (`ls`, `named-checkconf /etc/bind/named.conf`).
- [x] 1.2 Инвентаризовать уже делегированные префиксы (lease DB dhcpd6, `prefix6` в текущем конфиге, префиксы mikrotik/AP): `grep prefix6 /etc/dhcp/dhcpd6.conf`, записи из `/var/lib/dhcp/dhcpd.leases.6` — для выбора свободных границ пула PD.
- [x] 1.3 Проверить, слушает ли Tor TransPort (9050) IPv6-loopback на гейте (`ss -lntup | grep 9050`) — подтверждает план DNAT для гостевого IPv6.

## 2. firewall: атомарность загрузки и обработчики

- [x] 2.1 В `roles/firewall/templates/usr/local/bin/firewall-manager.sh.j2` `reload()` заменить на `load()` (файл правил начинается с `flush ruleset`, `nft -f` применяет его одной транзакцией). Проверка: `nft --check -f /etc/nftables/nftables.rules` и `systemctl reload firewall` на гейте без разрыва установленных соединений (тест с `iperf`/долгого ping через гейт во время reload).
- [x] 2.2 В `roles/firewall/handlers/firewall.yaml` gate по коду возврата: `failed_when: false` + `assert` по `rc`, stderr показывать предупреждением, а не молча пропускать reload. Проверка: `ansible-playbook deploy-gate.yaml --tags firewall --check --diff`; принудительно сломать правило в шаблоне (lokal-тест) — убедиться, что reload не выполнен и play падает с внятным сообщением.
- [x] 2.3 Удалить мёртвый `roles/firewall/templates/usr/local/bin/firewall-blackhole.sh.j2` (никуда не устанавливается, ссылки на несуществующие функции). Проверка: `grep -r blackhole roles/firewall` пусто.

## 3. firewall: loopback и гостевой IPv6

- [ ] 3.1 В `nftables.rules.j2` (`lo_rules`) безусловные acceptы `ip daddr 127.0.0.1/8` / `ip6 daddr ::1/128` с внутренних интерфейсов сузить до `meta l4proto {tcp, udp} th dport {{ merged_vars.tor.ports.transparent }}`; включить закомментированные drop-правила «loopback не из loopback» после exempt-правил. Проверка с клиентa из LAN: `curl -m3 http://10.0.0.1:3000` (Grafana на loopback) — отказ; гостевой Tor-выход — работает.
- [ ] 3.2 Раскомментировать и подключить таблицу `ip6 nat` (DNAT всего tcp/udp гостей на `[::1]:9050`); в `forward` accept для гостевого диапазона сузить до DNAT-адресов/порта прокси (по аналогии с v4). Проверка: с гостевого клиента c v6 — `curl -6 https://check.torproject.org` проходит как Tor-выход, прямой `curl -6 https://example.com` блокируется. Фолбэк 1.3 при неподтверждении: удалить accept-правила гость-IPv6 из forward (гостевой v6 не раздаётся radvd/DHCPv6) — зафиксировать выбранный вариант в PR.
- [ ] 3.3 Исправить `fe80::/16` → `fe80::/10` в `ipv6_spetial`. Проверка: `nft --check -f`, RA/ND на LAN не затронуты (`radvd --configtest` не связан, ping6 fe80-соседа работает).
- [ ] 3.4 Убрать из `nftables.rules.j2` мусор: закомментированные блоки `table ip filter`, `spetial_external`, `route_log`, `route_test`, netdev-цепочку и закомментированный include `hosts.define`; удалить неиспользуемую `firewall.all_to_internet` из `group_vars/all/all.yaml`. Проверка: `grep -n "all_to_internet" group_vars roles` пусто; `nft --check -f` проходит.

## 4. firewall: применимость к не-gate хостам

- [ ] 4.1 В `nftables.rules.j2` gate-блоки (`to_provider_*`, `mangle`, `ip nat`, `ip6 nat`, MSS-clamp `rt mtu`, `probes`/`default`) обернуть в условие по `external_interfaces | length > 0`; снять все `| first` по внешним интерфейсам при их отсутствии. Проверка: `ansible-playbook deploy-linux-servers.yaml --tags firewall --check --diff` (host cephos-mirzamon) проходит без undefined-ошибок.
- [ ] 4.2 В `hosts.define.j2` добавить guards: пропуск хостов без `network`, пропуск интерфейсов без версии IP и со значением `'dynamic'` (единый Jinja-паттерн с bind-шаблонами); set остаётся только по внутренним адресам. Проверка: `--check` deploy-linux-servers и deploy-gate, diff `hosts.define` не содержит внешних адресов probe-хостов.

## 5. firewall: скрипты управления

- [ ] 5.1 `route-tables-reload.sh.j2`: идемпотентность — `ip rule del ... 2>/dev/null || true` перед `ip rule add`, `ip route replace` вместо `add`. Проверка: двойной запуск на гейте, `ip rule show | sort | uniq -c` без дублей.
- [ ] 5.2 `provider_change.sh.j2`: next-hop kis (`networks.kis.gateway.ipv4.ip`), адрес rt (`networks.rt`), tуннельные адреса He.net (`networks.henet.tunnel.*`) шаблонизовать из `vars/network.yaml` вместо литералов. Проверка: `grep -E "109\.168|91\.210\.98\.61|216\.66" /usr/local/bin/provider_change.sh` пусто на гейте после deploy.
- [ ] 5.3 `firewall-mon.sh.j2`: парсинг dmesg переписать без ленивых квантификаторов (GNU sed ERE их не поддерживает) — awk или корректные жадные regex c явными разделителями `SRC=`/`DPT=`. Проверка: `echo` тестовой строки kernel-лога через скрипт даёт разобранный вывод; `bash -n` без ошибок.

## 6. bind: корректность конфигурации и зон

- [ ] 6.1 Безусловно удалить жёстко зашитый `include "/etc/bind/pri/cephos.live.zones.include"` из `named.conf.j2` — зона `cephos.live` ликвидирована, в `bind.zones` не переносится; на гейте удалить остатки старой зоны (`/etc/bind/pri/cephos.live*`). Проверка: `named-checkconf` на гейте; свежий рендер named.conf содержит только include-файлы, создаваемые ролью; `grep -rn "cephos.live" roles/` пусто.
- [ ] 6.2 Добавить в роль bind задачи по обеспечению файлов, которые named требует, но роль не создаёт: `rndc.key` (генерация `rndc-confgen -r /dev/urandom` при отсутствии, idempotent), `pri/localhost.zone` (минимальная зона, template), hint-файл корневой зоны (управляемый файл роли или перевод `zone "." file` на поставляемый пакетом `/var/bind/named.ca`). Проверка: `ansible-playbook deploy-gate.yaml --tags bind --check --diff` на гейте; после deploy `named-checkconf` без ошибок, `named-control status` работает.
- [ ] 6.3 В `roles/bind/tasks/main.yaml` снять `when: zone_hosts.changed` с задач генерации zones.include/zone-файлов (локальных и в `deploy_zone.yaml`): сериал-epoch перегенерируется каждый прогон — принять churn-notify вторичным NS. Проверка: повторный `--tags bind` прогон меняет serial в zone-файлах; `named-checkzone sheridan-home.local /etc/bind/pri/sheridan-home.local.zone` OK.
- [ ] 6.4 Реализовать PTR-зону внутренней IPv4-сети: наполнить `arpa.local.zone.j2` (SOA + PTR по обходу инвентаря как в `domain.local.zone.hosts.j2`), задекларировать зону `{{ networks.home.subnet.ipv4.reverse }}` в `domain.local.zones.include.j2`. Проверка: `dig -x 10.0.0.<N> @127.0.0.1` возвращает имя хоста; `named-checkzone` для arpa-зоны OK.
- [ ] 6.5 В `domain.local.zone.hosts.j2` добавить guard `hostvars[h].network is defined` (хосты без `network` не должны ломать рендер на гейте). Проверка: `--check` на гейте с временным хостом без `network` в инвентаре не падает (lokal-проверка, не коммитить хост).

## 7. dhcp

- [ ] 7.1 `dhcpd6.conf.j2`: `option dhcp6.preference 255` → `254` (255 = «не использовать сервер», RFC 8415). Проверка: `dhcpd -6 -t -cf /etc/dhcp/dhcpd6.conf`; `tshark -i <internal> -Y dhcpv6 -c 5` показывает preference=254 (или дождаться клиента).
- [ ] 7.2 `dhcpd4.conf.j2`: `option domain-name-servers`/`option time-servers` задать IP гейта вместо FQDN `ns.`/`ntp.`. Проверка: при остановленном named `systemctl restart dhcpd@4` успешен; `dhcpd -4 -t` OK.
- [ ] 7.3 `dhcpd6.conf.j2`: `prefix6 <start> <end> / 64` — задать различные границы пула внутри `delegated /48` вне `:1::/64` (home) и `:1024::/64` (slaac), значения вынести в `vars/network.yaml` (`delegated.pool`). Проверка: `dhcpd -6 -t` OK; по возможности — запрос PD от тестового клиента (odhcp6c/dhclient) с получением префикса.
- [ ] 7.4 `dhcpd@.service.j2`: добавить `Restart=on-failure`, `RestartSec=2s` и hardened-настройки по образцу `radvd.service` (с учётом записи lease-файлов в `/var/lib/dhcp`). Проверка: `systemctl kill -s KILL dhcpd@4` — сервис сам поднимается; lease-файл не повреждён (`dhcpd -4 -t` OK).
- [ ] 7.5 В `dhcpd4.conf.j2`/`dhcpd6.conf.j2` добавить guards `network is defined`/`!= 'dynamic'` в цикл резервирований (по образцу bind). Проверка: `--check` deploy-gate OK; `dhcpd -4 -t`, `dhcpd -6 -t` OK.

## 8. Итоговая проверка

- [ ] 8.1 Полный `ansible-playbook deploy-gate.yaml --check --diff` без ошибок и с ожидаемым диффом по всем трём ролям. Команды-гейты: `nft --check -f /etc/nftables/nftables.rules`, `named-checkconf`, `named-checkzone` для всех зон, `dhcpd -4 -t`, `dhcpd -6 -t`, `radvd --configtest`.
- [ ] 8.2 Применить на живом гейте (firewall → bind → dhcp) и прогнать smoke-матрицу: рекурсия из LAN, AXFR/notify вторичным NS, lease v4/v6 гостю и зарезервированному хосту, гостевой Tor-выход v4 и v6, блокировка прямого v6 гостя, недоступность loopback-портов гейта из LAN, PTR-резолвинг, `ip rule` без дублей после двойного route-tables-reload.

## Workflow follow-up

- После подтверждения smoke-тестов — заархивировать change (`openspec archive`), main-спеки `gate/dhcp`, `gate/dns`, `gate/firewall` будут созданы при архивации.
