# Design

## Context

Мотивация — в `proposal.md`. Текущая реализация (рабочее дерево, подтверждено чтением `roles/firewall/templates/etc/nftables/nftables.rules.j2`, `roles/tor/templates/etc/tor/torrc.j2`, `roles/bind/templates/etc/bind/named.conf.j2`):

- Onion-путь: torrc `VirtualAddrNetworkIPv4 172.16.0.0/12`, `VirtualAddrNetworkIPv6 abcd::/64`, `AutomapHostsOnResolve 1`, `TransPort [::1|127.0.0.1]:9050`, `DNSPort :9053`; named форвардит зону `onion.` на `[::1]:9053`. Цепочки `onion_to_tor` (accept forward по виртуальным подсетям + DNAT в прозрачный порт) действуют на все внутренние хосты, включая гостей.
- Гостевой Tor: `guests_to_tor` — forward-acceptы v4/v6 по диапазонам `networks.home.ranges.guests` и DNAT **всего** v4 tcp/udp гостей в `127.0.0.1:9050` (в `ip nat`); блок `table ip6 nat` целиком закомментирован. Следствие: v4-гости сейчас целиком в Tor, а v6-гости проходят по forward-acceptу `guests_to_tor` наружу БЕЗ Tor и без ограничений по портам (дыра). После DNAT v4-пакет с виртуальным/любым daddr уходит в hook input (доставка в TransPort через unconditional-accept `lo_rules` «internal → 127.0.0.1/8»), т.е. forward-acceptы для v4 tcp/udp — фактически декорация.
- Принудительный Tor по реальным адресам: `to_tor` (`vars/tor.yaml`: telegram DC, openai, tor-check) → цепочки `other_to_tor` в inet-forward и ip-nat для всех хостов; `vars/tor.yaml` подключён только в `deploy-gate.yaml`.
- Гостевой v4 masquerade уже есть (диапазон гостей внутри `networks.home.subnet.ipv4` → postrouting masquerade по внешним интерфейсам).
- `network_services` содержит именованные svc-множества (web, Telegram, Whatsapp, Google…), они используются групповыми/хостовыми цепочками `group__*`/`host__*` для owned-сегмента; гости в инвентаре не состоят (группа `[guests]` пуста), поэтому для них нужен диапазонный, а не set-механизм.

## Goals / Non-Goals

**Goals:**
- Tor в правилах — только по виртуальным onion-подсетям; `other_to_tor`/`to_tor` удалены.
- Гостевой forward: прямой доступ по базовым портам 53/80/443 (tcp+udp, v4+v6) через `to_provider_*`; остальное — drop.
- Резолвинг `.onion` для гостей через named гейта работает без изменений.

**Non-Goals:**
- Сужение безусловных loopback-acceptов `lo_rules`, атомарность reload, `fe80::/10` и прочие дефекты из ранее отменённого аудита — отдельное будущее изменение (этот change на них не влияет: onion-путь по-прежнему требует accept «internal → 127.0.0.1:9050», который сейчас входит в широкий unconditional-accept).
- Включение/починка IPv6-DNAT для onion (`table ip6 nat` остаётся закомментированным как сейчас) — осознанный перенос; при этом v6-onion forward-accept сохраняется как есть (без DNAT он бессмысленен, но и безвреден до отдельного change).
- 3proxy (`roles/3proxy/`, HTTP/SOCKS на гейте с parent в Tor-порты) — остаётся как есть (решение пользователя): явный Tor-путь через аутентифицированный прокси не является «принудительным перенаправлением» и требованиями спеки не запрещён.
- Перестройка гостевой сегментации (VLAN и т.п.) — гости остаются в общей подсети с range-разграничением.
- Изменения torrc (SOCKS/DNS/HTTP-порты, мосты) и DNS-опций DHCP.

## Decisions

1. **`guests_direct` вместо `guests_to_tor`:**
   ```
   chain guests_direct {
     <iif internal> ip  saddr { <guests.first.ipv4.ip>-<guests.last.ipv4.ip> } meta l4proto { tcp, udp } th dport { 53, 80, 443 } counter goto to_provider_ipv4  comment "[guests->direct]"
     <iif internal> ip6 saddr { <guests.first.ipv6.ip>-<guests.last.ipv6.ip> } meta l4proto { tcp, udp } th dport { 53, 80, 443 } counter goto to_provider_ipv6 comment "[guests->direct] ipv6"
   }
   ```
   `jump guests_direct` в forward — сразу после `jump onion_to_tor` (в текущем forward — восстановленная WIP-версия шаблона — порядок: MSS-clamp `rt mtu`, `global, network_groups, network_hosts, slaac_devices_ipv6, onion_to_tor, guests_to_tor, other_to_tor`). Порядок onion→guests функциональности не меняет (v4-onion tcp/udp до forward не доходит — DNAT уводит пакет в input), но сохраняет читаемую иерархию «сначала специальные, потом общие». Порты — литеральный набор `{53,80,443}`: по ответу пользователя базовые протоколы важнее точечных svc-множеств; изменения в `vars/network_services.yaml` не требуются. Альтернатива `@service__web`+список — отклонена (гостям нужен обобщённый web/облака, а не фиксированный перечень; новые сервисы не должны требовать правок firewall).
2. **Удаление `other_to_tor` целиком** (цепочки в inet-forward и `ip nat`, прыжки, цикл `{% for t_entry in to_tor %}`) + `vars/tor.yaml` удаляется из репозитория и из `vars_files` `deploy-gate.yaml`. Telegram/OpenAI для owned-хостов обслуживаются существующими сервисными цепочками (`telegram` svc и т.п.); для гостей — попаданием в 443. Альтернатива «оставить для owned» отклонена ответом пользователя.
3. **Гостевой DNS 53 в forward разрешён** (входит в базовый набор): гость может использовать публичные резолверы в обход named гейта — осознанный компромисс; `.onion` при этом для гостей остаётся нерабочим в обход гейта (публичные резолверы onion недают), так что onion-резолвинг централизован.
4. **Маскерад и state-обработка не меняются:** established/related accept в `global` возвращает гостевые сессии; v4 postrouting masquerade покрывает гостевые адреса (подсеть home целиком); v6 идёт нативно через henet-туннель как у owned-хостов.
5. **Пустых «мертвых» цепочек не оставляем:** `guests_to_tor` переименовывается в `guests_direct` с новым содержимым; в `ip nat` `chain guests_to_tor {...}` и `chain other_to_tor {...}` удаляются вместе с прыжками из `prerouting`.

## Risks / Trade-offs

- Гости теряют анонимность/обход блокировок через Tor — явное требование; onion-доступ для них сохраняется.
- Гостевые приложения на нестандартных портах (VPN-клиенты, пилинг мессенджеров за пределами 443, игровые сессии) будут блокироваться — ожидаемо; при необходимости список портов расширяется одной правкой шаблона (либо подключается svc-множество `high_ports` — точечное будущее решение).
- Удаление `other_to_tor` меняет маршрут Owned-хостов к OpenAI/Telegram DC с Tor-цепочек на прямые: если провайдерский путь к OpenAI недоступен, сервис у этих хостов деградирует — решение пользователя («буквально»), при необходимости вернём через будущий change по owned-политикам.
- Изменение правил гостевого трафика — видимое для подключённых гостей (обрыв Tor-сессий при reload); reload файрвола сейчас неатомарен (reload = clear+start в `firewall-manager.sh`) — окно без правил при применении; mitigation: применять в ти час/ночью, следующий change по firewall-обработчикам закроет проблему системно.
- v6 onion остаётся нерабочим (закомментированная `ip6 nat`) — зафиксировано как перенос, не регресс.

## Migration Plan

1. Рендер нового ruleset на гейт в обход применения: копии `nftables.rules` + сетов в `/tmp`, `nft --check -f` под sudo.
2. Применить (`firewall-manager.sh load`/reload на гейте через роль), затем smoke-матрица (см. tasks).
3. Откат — `git revert` правок шаблона/переменных + повторный deploy; точечный характер изменений (только гостевые/`other_to_tor`-строки) позволяет быстрый ручной возврат.

## Open Questions

- Нужен ли гостям UDP 53 действительно открытым (публичные резолверы) или ограничить 53/80/443 только tcp+udp 443/80 — решается на smoke-этапе по фактическому трафику гостей; текущий план включает 53 по ответу пользователя.
- Появится ли спрос на «расширенный гостевой набор» (high_ports для voice-релий мессенджеров) — наблюдать после выката.
- Гостевой v6 после сужения до базовых портов: мессенджерные голосовые сессии за пределами 443/высокочастотные UDP-релеи могут блокироваться — наблюдать после выката (расширение набора — одна правка шаблона).
