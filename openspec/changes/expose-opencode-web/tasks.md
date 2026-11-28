# Tasks

## 1. Секреты

- [x] 1.1 Пользователь вносит в `vars/vault.yaml` блок `opencode_secrets.auth.login: sheridan` и `opencode_secrets.auth.password` (поток `tools/decrypt-vault.sh` → правка → `tools/encrypt-vault.sh`)
- [x] 1.2 Проверить, что `vars/vault.yaml` снова зашифрован, и прогнать `python3 -m tests.test_secret_policy`

## 2. DNS

- [x] 2.1 В `roles/bind/defaults/main.yaml` добавить в members зоны `sheridan-home.ru` запись `ai` (CNAME на `gate`), по образцу `www`/`alice`
- [x] 2.2 Check-прогон: `ansible-playbook deploy-gate.yaml --limit gate --tags bind --check --diff --skip-tags packages` — в диффе зоны видна новая запись

## 3. nginx

- [x] 3.1 Создать `roles/nginx/templates/etc/nginx/sites/ai.conf.j2`: TLS на `ssl_certificate_nginx`, слушание внешних интерфейсов (kis v4, rt v4, he v6) по образцу внешнего блока `simple_proxy.conf.j2`, `auth_basic` + `auth_basic_user_file /etc/nginx/sites/ai.auth` на всём server, 80→301 https, `proxy_pass http://10.0.0.10:4096` с `Host $http_host`, `X-Real-IP`/`X-Forwarded-*`, upgrade-заголовками, `proxy_buffering off` и read/send timeout 1h
- [x] 3.2 В `roles/nginx/tasks/main.yaml` добавить условный (`inventory_hostname in groups.gateways`) блок: htpasswd-файл `ai.auth` (логин/пароль из `opencode_secrets.auth.*`, owner nginx, `no_log: true`), шаблон `ai.conf.j2` → `/etc/nginx/sites/ai.conf` с notify `reload nginx`, logrotate `nginx-ai` по образцу `simple_proxy.yaml`
- [x] 3.3 Проверить синтаксис: `ansible-playbook deploy-gate.yaml --limit gate --tags nginx --check --diff --skip-tags packages` (в check-mode htpasswd-модуль не должен падать; при проблемах — `--tags nginx` с `--diff` и ручная сверка)

## 4. Деплой и проверка (выполняет только пользователь)

- [ ] 4.1 Деплой пользователем: `ansible-playbook deploy-gate.yaml --limit gate --tags bind,nginx --skip-tags packages` (или раздельно), при запущенном на spc `opencode web --hostname 10.0.0.10`
- [ ] 4.2 Проверить DNS: `dig ai.sheridan-home.ru` с первичного и вторичного NS — CNAME на gate и внешние адреса
- [ ] 4.3 Проверить доступ: `curl -i https://ai.sheridan-home.ru/` без кредов → 401; с `-u sheridan:*** → 200; HTTP-запрос → 301 на https
- [ ] 4.4 Проверить UI из интернета: вход, долговременная сессия без обрыва событий (SSE), WebSocket-обмен; убедиться, что сам spc (`http://10.0.0.10:4096`) из LAN по-прежнему открывается без пароля

## Workflow follow-up

- Архивация change после успешного деплоя: `openspec-archive-change` (синк спеки `gate/external-access` в основные спеки)
