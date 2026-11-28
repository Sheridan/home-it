# Proposal

## Why

Нужен доступ из интернета к `opencode web`, который запускается вручную на spc (`opencode web --hostname 10.0.0.10`, слушает `10.0.0.10:4096`). В версии opencode 1.19.6 нет встроенной авторизации, поэтому единственная защита для интернет-доступа — basic auth на nginx-gate. Домашняя LAN считается доверенной: прямой доступ к `10.0.0.10:4096` изнутри остаётся без пароля, изменения на spc не требуются.

## What Changes

- В публичной зоне `sheridan-home.ru` появляется запись `ai CNAME gate` (`roles/bind/defaults/main.yaml`, зона отдаётся вторичным NS по notify).
- В роли nginx на gate разворачивается vhost `ai.sheridan-home.ru`: TLS на существующем wildcard-сертификате `*.sheridan-home.ru`, `auth_basic` (логин `sheridan`, пароль из vault), `proxy_pass` на `http://10.0.0.10:4096` с поддержкой WebSocket/SSE (отсутствие буферизации, удлинённые read-таймауты, upgrade-заголовки).
- В `vars/vault.yaml` добавляются учётные данные basic auth для этого vhost (по образцу существующих записей).
- Без изменений: spc (фаервол не включается, opencode запускается вручную), сертификат, firewall gate (`web_external` уже открыт), generic-шаблон `simple_proxy.conf.j2` не модифицируется.

## Capabilities

### New Capabilities

- `gate/external-access`: публикация внутренних сервисов наружу через gate — публичные CNAME-алиасы зоны `sheridan-home.ru`, HTTPS реверс-прокси с basic auth для интернет-трафика, проксирование long-lived соединений (WebSocket/SSE); доступ из доверенной LAN идёт мимо аутентификации.

### Modified Capabilities

<!-- пусто: gate/dns описывает только внутреннюю зону sheridan-home.local; запись публичной зоны покрывается новой capability -->

## Impact

- `roles/bind/defaults/main.yaml` — member `ai` в зоне `sheridan-home.ru`
- `roles/nginx/` — новый шаблон vhost + задача развёртывания (htpasswd), только для gate
- `vars/vault.yaml` — новые креды (в git только в зашифрованном виде)
- Деплой: `deploy-gate.yaml` тег `nginx` (и `bind` для зоны); фактический запуск деплоя — за пользователем
