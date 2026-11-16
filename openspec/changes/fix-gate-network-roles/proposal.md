# Proposal

## Why

Аудит ролей `dhcp`, `bind` и `firewall` выявил ряд реальных дефектов: неатомарная перезагрузка файрвола (окно без правил), доступность loopback-сервисов гейта со всей внутренней сети, обход Tor-ограничения гостями по IPv6, некорректный `dhcp6.preference 255` (клиенты не будут использовать сервер), жёстко зашитый include несуществующей зоны в `named.conf` и неработоспособность роли `firewall` на не-gate хостах. Эти проблемы снижают безопасность и надёжность домашней сети и требуют исправления.

## What Changes

- **firewall**: `firewall-manager.sh reload` становится атомарным (загрузка единым батчем `nft -f`, без предварительного `flush`); правила `internal → 127.0.0.1/8` и `::1/128` ограничиваются портами прозрачного прокси Tor вместо приёма любого трафика на loopback; гостевой IPv6 перестаёт быть «дырой» (ограничение сервисами/Tor вместо accept-all либо явный запрет); роль перестает ломаться на хостах без внешних интерфейсов (шаблоны rules не используют несуществующие интерфейсы); исправляются скрипты `route-tables-reload.sh` (идемпотентность) и `firewall-mon.sh` (sed-ERE с `.+?`); мёртвый шаблон `firewall-blackhole.sh.j2` удаляется; `provider_change.sh` переводится на переменные из `vars/network.yaml`; исправляется `fe80::/10`; unused-переменная `firewall.all_to_internet` удаляется либо подключается.
- **bind**: удалить жёстко зашитый `include "/etc/bind/pri/cephos.live.zones.include"` — зона `cephos.live` ликвидирована и не переносится; внешние зоны декларируются только через данные `bind.zones`; заодно удаляются остатки старой зоны на гейте (`/etc/bind/pri/cephos.live*`); исправляется зависимость повторной генерации zone-файла только от изменения hosts-подмножества; reverse-PTR зоны для внутренней сети (текущий TODO) — либо реализуются, либо явно фиксируются как отложенные.
- **dhcp**: `option dhcp6.preference` меняется с 255 (запрет использования сервера по RFC 8415) на валидное значение; опции `domain-name-servers`/`time-servers` в `dhcpd4.conf` задаются IP-адресами вместо FQDN (иначе dhcpd падает при старте, если named ещё не поднялся); `prefix6 net net / 64` (пустой пул PD) исправляется на корректный диапазон делегирования; сервисным юнитам `dhcpd@`/`radvd` добавляются `Restart=` и hardened-настройки (единообразно с `radvd.service`).
- Общие: шаблоны, обходящие весь inventory (`network`-переменные хостов), получают guards на отсутствие `network`/версий IP/значение `dynamic` (единый паттерн для `dhcp`, `bind`, `firewall`).

## Capabilities

### New Capabilities
- `gate/dhcp`: поведение DHCPv4/DHCPv6-сервера и RA на гейте (резервирования, пулы гостей, параметры optioins, корректность delegated prefix, жизненный цикл сервисов).
- `gate/dns`: поведение DNS-сервера на гейте (рекурсия для внутренней сети, авторитетные внешние зоны, вторичные NS, генерация zone-файлов).
- `gate/firewall`: поведение nftables-файрвола гейта (политики input/forward, гостевая изоляция, Tor-перенаправление, атомарность загрузки правил, политика маршрутизации по fwmark).

### Modified Capabilities
<!-- Основных спеков в репозитории нет (openspec/specs пуст) — все три возможности создаются заново как delta-спецификации. -->

## Impact

- `roles/firewall/` — `templates/usr/local/bin/firewall-manager.sh.j2`, `route-tables-reload.sh.j2`, `firewall-mon.sh.j2`, `provider_change.sh.j2`, `nftables.rules.j2`, `hosts.define.j2`, `hosts.set.j2`; удаление `firewall-blackhole.sh.j2`; `handlers/firewall.yaml`; `group_vars/all/all.yaml` (`firewall.all_to_internet`); `deploy-linux-servers.yaml` (роль firewall на не-gate).
- `roles/bind/` — `templates/etc/bind/named.conf.j2`, `tasks/main.yaml`; удаление остатков старой зоны на гейте: `/etc/bind/pri/cephos.live*`.
- `roles/dhcp/` — `templates/etc/dhcp/dhcpd4.conf.j2`, `dhcpd6.conf.j2`, `templates/etc/systemd/system/dhcpd@.service.j2`, `radvd.service.j2`.
- Риск: изменения правил меняют трафик гостей и доступность loopback-сервисов — требуется проверка на живом гейте (`nft --check`, `dhcpd -4 -t`/`-6 -t`, `named-checkconf`/`named-checkzone`).
