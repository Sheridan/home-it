# Proposal

## Why

При расследовании подозрения «fail2ban пропускает IPv6» на gate подтверждено: состояние банов fail2ban разъехалось с реальным enforcement в nft. После деплоя firewall 21 дек (`flush ruleset` стёр весь ruleset вместе с таблицей `inet f2b-table`) 239 IPv4-банов и все 4 IPv6-бана перестали действовать — атакующие могли продолжать брутфорс весь оставшийся bantime (до недели). fail2ban не пересинхронизирует баны после внешнего изменения таблицы, а рестарт не помогает: при `dbpurgeage = 1d` < `bantime = 1w` тикеты старше суток уже вычищены из sqlite.

Попутно выяснилось: роль `roles/fail2ban` мертва (никогда не включалась в плейбуки, конфиги на хосте живут вручную и полу-дистрибутивно), а базовая защита input-пути имеет дыры — нет капа новых соединений на внешний интерфейс (путь к исчерпанию conntrack при SYN-флуде), а catch-all лог `Input dropped:` (64/с) прокручивает волатильный journald гейта за минуты, убивая аудит fail2ban и семантику `findtime`.

Приоритеты оператора: домашний интернет должен работать всегда; сети провайдеров не должны легко сканировать порты; пинги и трассировка на gate обрабатываются штатно.

## What Changes

- **firewall: семантика применения.** `firewall-manager.sh` (`clear()`) и `nftables.rules` больше не выполняют глобальный `flush ruleset` — firewall удаляет и пересоздаёт только свои таблицы (`inet filter`, `ip mangle`, `ip nat`). Состояние чужих подсистем (таблица `inet f2b-table` fail2ban) переживает деплои firewall.
- **firewall: защита input-пути.** Кап новых соединений на каждый внешний интерфейс (`ct state new limit rate over N/s`, N щедрый — домашний трафик не приближается); rate catch-all лога дропов снижен до диагностической капли (~1/с, счётчики сохраняются). Штатная обработка ping (ICMP) и traceroute (TTL-exceeded, UDP 33434–33524) явно сохраняется и проверяется сценариями.
- **роль fail2ban оживает.** Роль разворачивает все конфиги из репозитория (`jail.d/sshd.conf`, `action.d/nftables.conf` ← переименование мёртвого `nft.conf.j2`, `filter.d/sshd.conf`, `fail2ban.conf` с `dbpurgeage = 1w` ≥ bantime), адекватные хендлеры (вместо мёртвого «restart all streams»); подключается в `deploy-gate.yaml`; дистрибутивный `jail.conf` не трогается (весь кастом — в `jail.d/`); чистятся осиротевшие CONFIG_PROTECT-хвосты `._cfg*`.
- **скоуп банов — только внешние интерфейсы.** nft-правила action'а получают `iifname { ... }` из инвентарных данных (`network | selectattr('ifname', 'match', 'external_.*')` → external_kis_0, external_rt_0, external_he_0); баны никогда не действуют на internal-трафик — LAN-доступ к gate не отвалится даже при ошибке ignoreip.
- **nginx-джейл.** Новый джейл `nginx-http-auth` (защита basic-auth от брутфорса; фильтр проверяется `fail2ban-regex` по живым логам гейта до включения), опционально `nginx-limit-req`. Бан-правила наследуют iifname-скоуп.
- **миграция на gate с нуля.** Снимок бан-листа → удаление рукотворной `f2b-table` → рестарт fail2ban (таблица пересоздаётся actionstart'ом из репозиторного шаблона с iifname-правилами) → активные атакующие ребанятся естественно (maxretry=1, минуты).
- **BREAKING (эксплуатационно).** После изменения firewall прямой `nft -f nftables.rules` на «грязном» состоянии падает (файл больше не самодостаточен к флешу) — точка входа только `firewall.service`/`firewall-manager.sh`. Новая семантика применяется и на хостах `servers_linux` (cephos ×3) — для них это изменение поведения reload.

## Capabilities

### New Capabilities
- `gate/fail2ban`: enforcement банов на гейте — конфиги под управлением Ansible-роли, скоуп банов только по внешним интерфейсам, персистентность и восстановление банов после рестарта сервиса, джейлы sshd и nginx, ignoreip из инвентарных переменных.

### Modified Capabilities
- `gate/firewall`: меняются требования к применению конфигурации — firewall владеет только своими таблицами и не стирает состояние других подсистем глобальным `flush ruleset`; добавляются требования к защите input-пути (кап новых соединений на внешний интерфейс, капаемый лог дропов) с сохранением штатной обработки ping/traceroute.

## Impact

- `roles/firewall/`: шаблоны `etc/nftables/nftables.rules.j2`, `usr/local/bin/firewall-manager.sh.j2`; `defaults/main.yaml` (новые переменные: кап новых соединений, rate лога дропов). Хосты: gate + `servers_linux` (cephos ×3).
- `roles/fail2ban/`: оживление — tasks (развёртывание шаблонов, service enabled/started), handlers, шаблоны (`nft.conf.j2` → `nftables.conf.j2` с iifname-скоупом и per-family blocktype, `fail2ban.conf.j2` с `dbpurgeage = 1w`, `jail.d/sshd.conf` с ignoreip из переменных, новый `jail.d/nginx.conf`); подключение в `deploy-gate.yaml`.
- Хост gate: ручные конфиги `/etc/fail2ban` → под управлением роли; миграция `f2b-table` с нуля; чистка `._cfg*`.
- `deprecated.md`: fail2ban больше не роль-сирота (отметку снять).
- `expose-opencode-web` (in-flight): его необязательный follow-up «fail2ban-джейл для nginx» покрывается этим change'ом — связь указать при архивации того change'а.
- Верификация: qemu-стенд (`tests/qemu-testbed`) — сценарии ping/traceroute/ssh/dns/http(s), скан, SYN-флуд; прод по правилам AGENTS.md (check-first → явное разрешение оператора → apply → внешняя проверка).
- Вне объёма (follow-up): персистентность journald на gate (корень потери аудита и семантики findtime); per-source наказание за сканы (возможен только после починки journald); fail2ban на других хостах.