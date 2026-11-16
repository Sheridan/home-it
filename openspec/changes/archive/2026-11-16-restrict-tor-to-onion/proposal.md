# Proposal

## Why

Сейчас Tor на гейте навязан всему гостевому трафику (все tcp/udp гостей DNAT-ятся в прозрачный порт Tor) и дополнительно принудительно гонит через Tor конкретные реальные адреса (Telegram DC, OpenAI, tor-check) для всех внутренних хостов (`to_tor` в `vars/tor.yaml`). Гости не могут выйти в обычный internet по базовым протоколам, а провайдер-зависимые сервисы owned-хостов непредсказуемо уходят в Tor-цепки. Требуется модель: Tor — только для onion-хостов (доступ + резолвинг), гости — прямой internet по базовым портам.

## What Changes

- Удалить принудительный Tor для гостей: цепочки `guests_to_tor` (accept-forward v4/v6 + DNAT всего tcp/udp гостей в `127.0.0.1:9050` — v6-DNAT `[::1]:9050` сейчас только в закомментированном блоке `ip6 nat`) из `nftables.rules.j2` исчезают. Фактически: v4-трафик гостей сейчас идёт через Tor, а v6-трафик гостей проходит в internet вообще libre (accept-all в forward при неработающем v6-DNAT) — этот change закрывает и v6-дыру, сужая гостей до базовых портов.
- Вместо них — новая цепочка `guests_direct`: forward-accept трафика гостей (v4-диапазон `ranges.guests` и v6-диапазон) по базовым портам **tcp/udp 53, 80, 443** (443/udp = QUIC) с переходом в `to_provider_ipv4`/`to_provider_ipv6`; прочий forward-трафик гостей остаётся блокированным (политика drop).
- Удалить `other_to_tor` (принудительная прокладка реальных адресов через Tor для всех хостов LAN) из inet-forward и ip-nat; переменная `to_tor` и файл `vars/tor.yaml` удаляются вместе со ссылкой в `deploy-gate.yaml` — Telegram/OpenAI для owned-хостов идут по обычным групповым/хостовым сервисным цепочкам, для гостей — по базовым портам.
- Tor-путь для onion остаётся без изменений: цепочки `onion_to_tor` (accept+dnat виртуальных подсетей `172.16.0.0/12` и `abcd::/64` в прозрачный порт), резолвинг `.onion` через forward зоны `onion.` в named на Tor DNSPort — доступны всем внутренним хостам, включая гостей.
- Не является целью (осознанно вне рамок): сужение безусловных loopback-acceptов в `lo_rules` и прочие дефекты аудита ролей gate-сетей — остаются на будущие изменения.

## Capabilities

### New Capabilities
- `gate/firewall`: поведение nftables-файрвола гейта в части Tor-доступа и гостевого доступа в internet — когда трафик принудительно идёт в Tor, когда — напрямую провайдеру, когда — блокируется.

### Modified Capabilities
<!-- Единственная существующая main-спека inventory/merged-vars не затрагивается. -->

## Impact

- `roles/firewall/templates/etc/nftables/nftables.rules.j2` — цепочки `guests_to_tor` → `guests_direct`, удаление `other_to_tor` (inet-forward, ip nat).
- `vars/tor.yaml` — удаление файла (`to_tor`); `deploy-gate.yaml` — удаление строки `vars/tor.yaml` из `vars_files`.
- Не меняются: `roles/tor/` (torrc — TransPort/DNSPort/виртуальные подсети как были), `roles/bind/` (forward `onion.`), `roles/dhcp/` (гостевые диапазоны, DNS-опции), masquerade/postrouting (накрывает guest-адреса в составе домашней подсети).
- Риск поведения: гости теряют Tor-анонимизацию (осознанно); гостевые приложения, использующие нестандартные порты, останутся без доступа; проверка — живые smoke-тесты на гейте (`nft --check`, curl/резолв из гостевого сегмента, onion-доступ).
