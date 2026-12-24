# Proposal

## Why

Wildcard-сертификат `*.sheridan-home.ru` для nginx на gate истёк 06.12.2026 и до сих пор отдаётся наружу (`https://ai.sheridan-home.ru`). Продление было полностью ручным: у линии certbot `authenticator = manual` (wildcard = только DNS-01 = TXT-запись руками), таймера certbot на хосте нет, `renewal-hooks` пусты — сертификат протух 16 дней назад, и этого никто не заметил. Вторая линия `cephos.live` тоже истекла, а домен не восстанавливается (регистратор запросил слишком высокую цену за продление) — сертификат мёртв и подлежит удалению. Нужна автоматизация продления: systemd-таймер + DNS-01 через nsupdate в локальный BIND (зона `sheridan-home.ru` самохостящаяся на gate).

## What Changes

- Расширение роли `letsencrypt` (сейчас это заглушка с манифестом пакетов, не включённая ни в один плейбук):
  - генерация TSIG-ключа на хосте (`tsig-keygen`, по образцу роли dyn_dns — секретов в repo и vault не появляется);
  - hook-скрипты DNS-01 (`--manual-auth-hook` / `--manual-cleanup-hook`): nsupdate TXT-записи `_acme-challenge` в локальный BIND + ожидание распространения;
  - deploy-hook, перезагружающий `nginx-daemon` после успешного продления;
  - таймер `certbot-renew` (2 раза в сутки, `Persistent=true`) через `systemd_unit/setup_timer` (паттерн logrotate).
- Роль `bind`:
  - `named.conf.j2`: include файла acme-ключа; удаление висячего `include "/etc/bind/pri/cephos.live.zones.include"` (файла нет в repo — host-drift, домена больше нет);
  - `domain.external.zones.include.j2`: замена `allow-update { none; }` на `update-policy` с grant только на `_acme-challenge.<zone>` TXT для acme-ключа + `journal` в запись-доступный named каталог (требование спеки `gate/dns`).
- `deploy-gate.yaml`: подключение роли `letsencrypt` (тег `letsencrypt`) перед `bind` — файл ключа должен существовать до появления include в named.conf.
- Операции на хосте gate (check-first, только с разрешения оператора): удаление линии `cephos.live` (`certbot delete`) и сиротского zone-include на хосте; миграция линии `sheridan-home.ru` с `installer = nginx` на certonly-линию (конфиг nginx остаётся под управлением repo); первичное продление истёкшего `*.sheridan-home.ru` через новый механизм — заодно тест механизма.
- `TODO.md`: записи в «Будущие работы» — делегация `sheridan-home.ru` (4 из 5 NS мертвы: REFUSED/timeout, живой только NS на динамическом IP gate; влияет на надёжность DNS-01 валидации, разбирается отдельно), мониторинг истечения сертификатов и сиротский zone-файл `дедушке.рф` на gate (`/etc/bind/pri/xn--d1aacby7c9a.xn--p1ai.zone`, на named.conf не ссылается).

Вне scope: чистка делегации у регистратора, мониторинг истечения сертификатов (telegraf x509 / observer-алерт — отдельная нить), управление `options-ssl-nginx.conf` и `ssl-dhparams.pem` из repo (кандидаты в реестр drift'а, не срочно).

## Capabilities

### New Capabilities

- `gate/tls-certificates`: автоматическое продление Let's Encrypt wildcard-сертификатов для nginx на gate — DNS-01 challenge через локальный BIND (scoped TSIG-ключ + nsupdate-hooks), systemd-таймер продления, перезагрузка nginx после продления без вмешательства certbot в конфиги, управляемые из repo.

### Modified Capabilities

<!-- пусто: gate/dns описывает только внутреннюю зону sheridan-home.local;
     его требование «Журнал динамических обновлений зоны» уже покрывает нашу
     новую update-policy-зону — спец просто исполняется, текст не меняется.
     Публичная зона sheridan-home.ru и TLS-сертификаты не покрыты существующими
     спеками. -->

## Impact

- `roles/letsencrypt/` — задачи, defaults, новые шаблоны (hook-скрипты, deploy-hook)
- `roles/bind/` — `named.conf.j2`, `domain.external.zones.include.j2`
- `deploy-gate.yaml` — новая роль с тегом `letsencrypt`
- `TODO.md` — follow-up запись про делегацию
- Хост gate: `/etc/bind` (ключ, конфиг зоны), `/etc/letsencrypt` (линия, hooks, `renewal-hooks/deploy`), systemd (`certbot-renew.timer`/`.service`), nginx (reload после продления)
- Пакеты: новых не нужно — `app-crypt/certbot` и `app-crypt/certbot-nginx` уже в манифесте роли и установлены на gate; `nsupdate` предоставляет `net-dns/bind` (манифест роли bind)
- Секреты: новых нет — TSIG-ключ генерируется на хосте (паттерн dyn_dns), в vault и repo не попадает