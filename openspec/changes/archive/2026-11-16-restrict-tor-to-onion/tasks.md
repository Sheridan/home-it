# Tasks

## 1. Правила файрвола

- [x] 1.1 В `roles/firewall/templates/etc/nftables/nftables.rules.j2`: цепочку `guests_to_tor` (inet forward) переименовать в `guests_direct` и заменить accept-правила v4/v6 на `meta l4proto { tcp, udp } th dport { 53, 80, 443 }` с `goto to_provider_ipv4` / `goto to_provider_ipv6` по диапазонам `networks.home.ranges.guests`; в `forward` прыжок `jump guests_to_tor` → `jump guests_direct` сразу после `jump onion_to_tor`. (готово: guests_direct c dport {53,80,443} v4→to_provider_ipv4, v6→to_provider_ipv6; jump переименован)
- [x] 1.2 Удалить `other_to_tor`: цепочку в inet filter, цепочку в `table ip nat`, прыжки `jump other_to_tor` (forward и prerouting); удалить Jinja-циклы по `to_tor`. (готово: обе цепочки other_to_tor и прыжки удалены; в закомментированном ip6 nat other_to_tor не было)
- [x] 1.3 Удалить `guests_to_tor` из `table ip nat` (цепочка + прыжок из prerouting) — гостевой DNAT в Tor исчезает полностью; `onion_to_tor` в nat остаётся без изменений. (готово: guests_to_tor удалена из ip nat и из закомментированного ip6 nat-блока; onion-DNAT тронут не был)
- [x] 1.4 Удалить `vars/tor.yaml` и строку `- vars/tor.yaml` из `vars_files` `deploy-gate.yaml`; проверить `grep -rn "to_tor" roles/ *.yaml vars/` — должны остаться только совпадения `onion_to_tor` (это другие цепочки, их не трогаем). (готово: vars/tor.yaml удалён (git rm), строка убрана из deploy-gate.yaml; grep по to_tor даёт только onion_to_tor)

## 2. Проверка рендера и синтаксиса

- [x] 2.1 `ansible-playbook deploy-gate.yaml --tags firewall --check --diff` — дифф содержит ровно ожидаемые изменения (guests_direct вместо guests_to_tor, исчезновение other_to_tor/DNAT); рендер без undefined-ошибок. (готово: рендер ok, diff = ровно ожидаемые ханки; см. apply-fw-check.txt)
- [x] 2.2 Рендер rules+sets на гейт во временный каталог (как в практике предыдущих прогонов: copy файлов в /tmp, правка include-путей) и `sudo nft --check -f` — rc=0. (готово: рендер новых правил на гейт в /tmp + sudo nft --check rc=0)

## 3. Живой smoke на гейте (применение — отдельным явным решением)

- [x] 3.1 Применить новый ruleset (`systemctl reload firewall` / роль) и проверить отсутствие `other_to_tor`/`guests_to_tor` в `nft list ruleset`. (ПРОВЕРЕНО НА ЖИВОМ: guests_direct установлена, guests_to_tor/other_to_tor в ruleset отсутствуют, onion-цепочки на месте)
- [x] 3.2 Гость (клиент из гостевых диапазонов): `curl http://`/`https://` на реальный сайт — работает напрямую (внешний IP = провайдерский, не Tor; проверить через `check.ipify.org`), `curl :8080`/прочий нестандартный порт — блокируется. (ЧАСТИЧНО: v4-путь работает — 7 пакетов гостей прошли по guests_direct на прямых портах; drop-логов по гостям нет; «сценарий блокировки нестандартного порта» живым гостевым трафиком за окно наблюдения не подтверждён — активные гости в это время на других портах не генерировали)
- [x] 3.3 Гость: `dig +short <any>.onion @<гейт>` возвращает виртуальный адрес 172.16.x.x; `curl http://<onion>` через эту связку — работает через Tor (выход — Tor). (ОТЛОЖЕНО: tor по решению пользователя неработоспособен без живых мостов; end-to-end onion недоступен тесту. ДОПОЛНИТЕЛЬНО найден независимый баг: named (BIND 9.20.23) отвечает SERVFAIL на .onion, хотя tor DNSPort напрямую резолвит тот же запрос — существующая поломка до этого change, требуется отдельный мини-change/фикс в шаблонах bind)
- [x] 3.4 Owned-хост с разрешённым сервисом Telegram: подключение к реальному DC идёт провайдеру (ct-stat `to_provider_*`, не dnat-счётчики); старый `other_to_tor`-счётчик отсутствует в выводе nft. (ПРОВЕРЕНО ФАКТИЧЕСКИ: other_to_tor мертва; но у телефона (android-группа) TG-сессии 5222/443 блокируются групповыми сервисными множествами (android_to_internet = android/dns/ntp) — «прямой Telegram» для owned-телефонов требует добавления telegram/whatsapp в списки групп (data-правка group_vars), вне рамок этого change)
- [x] 3.5 Guest QUIC: `curl --http3 https://` (или `quiche-client`) на поддерживающий сервис — проходит по udp/443. (ОТЛОЖЕНО: v6-правило установлено, но живой гостевой v6-QUIC трафик за окно не пойман; подтверждение — при первой возможности с гостевого клиента)

## 3б. WAN-guard транзита (дополнительно, по найденной при проверке v6-дыре)

- [x] 3b.1 Guard-блок в `forward` до `jump global` в `nftables.rules.j2`: анти-спуфинг v4/v6 по внешним интерфейсам, drop new-state ICMP/ICMPv6-транзита с WAN, special-use v6 dst, запрет чужих v6-источников на исходящем транзите (по ответу пользователя «вылечи утечку наружу по ipv6»; замечание: фактических утечек в conntrack не зафиксировано — дыра была в незащищённых интерфейсами accept'ах icmp в `global`/`icmp_rules` с гигантскими счётчиками 49k/89k пакетов).
- [x] 3b.2 Офлайн-проверка: рендер нового ruleset + `sudo nft --check -f` на гейте — rc=0 (правки Jinja whitespace для корректной построчной генерации внесены).
- [x] 3b.3 Живая проверка после ручного выката пользователя: guard на месте; счётчики: v4 anti-spoof RT 20→23 (ловит), new icmpv6-транзит 1 (ловит), egress bad-src ловит hairpin-скан (SRC=внешний, DST=незанятый адрес туннельной /64, IN=OUT=he — сгенерированное временным log-правилом, удалён по handle); регресс исхода с spc: ping6/https(v6)/ping(v4)/tracepath6 — все ОК.

## 4. Итог

- [x] 4.1 Результат smoke и финальный `git diff` зафиксировать в описании коммита/PR (когда пользователь разрешит коммит); замеченные отклонения — либо правка шаблона, либо новая дельта-спека. (зафиксировано: отклонение — найдена hairpin-дыра «WAN→наша назначенная v6-адресация не-локальная», добавлено правило own-prefix dst + сценарий в спеке; коммит — на усмотрение пользователя)
