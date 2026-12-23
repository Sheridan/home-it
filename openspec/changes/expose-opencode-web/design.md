# Design

## Context

`opencode web` 1.19.6 запускается пользователем вручную на spc (`opencode web --hostname 10.0.0.10`), слушает `10.0.0.10:4096` и не имеет встроенной авторизации (проверено: `/api/info`, `/session`, `/event` отдают 200 без кредов).Gate уже отдаёт наружу несколько сервисов по отработанному паттерну: публичная зона `sheridan-home.ru` из `zone.members` в `roles/bind/defaults/main.yaml` (CNAME на gate, notify вторичным NS), wildcard-сертификат `*.sheridan-home.ru` (`ssl_certificate_nginx` в `group_vars/all/ssl.yaml`), firewall `web_external` (80/443 на kis/he/rt) открыт. Generic-шаблон `simple_proxy.conf.j2` не умеет basic auth и жёстко ставит `proxy_read_timeout 300s`, что рвёт SSE-поток opencode. Базовые требования — в спеке `gate/external-access`; мотивация — в proposal.md.

## Goals / Non-Goals

**Goals:**
- Единственный интернет-вход на opencode — `https://ai.sheridan-home.ru` за basic auth.
- Рабочие WebSocket и SSE через прокси.
- Конфиг декларативен в ansible, повторный деплой идемпотентен.

**Non-Goals:**
- Аутентификация или фаервол на spc (LAN доверенная, решение пользователя).
- Jail fail2ban для nginx-авторизаций (обсуждалось, не подтверждено — возможный follow-up). **Покрыто change'ом `gate-defense-hardening` (archived 2026-12-23): jail `nginx-http-auth` (filter `nginx-http-auth`, `banaction = nftables`, iifname-скоуп внешних интерфейсов) разворачивается ролью `roles/fail2ban` на gate; фильтр верифицирован `fail2ban-regex` по живым логам (33/33 матчей), бан-направление подтверждено на живых данных.**
- Модификация `simple_proxy.conf.j2` и перевод существующих сайтов на новый шаблон.
- systemd-обвязка/автозапуск opencode — процесс остаётся ручным.
- TLS-выдача: сертификат уже wildcard, covers `ai.sheridan-home.ru`.

## Decisions

1. **Выделенный шаблон `roles/nginx/templates/etc/nginx/sites/ai.conf.j2` вместо правки `simple_proxy.conf.j2`.** Нужны `auth_basic` и SSE-тюнинг (`proxy_buffering off`, длинные read/send timeout до 1h); правка shared-шаблона задела бы 5+ работающих сайтов. Альтернатива (опциональный блок `auth` в generic-шаблоне) отклонена: меняет код, используемый другими хостами, ради одного сайта.
2. **Вызов задачи — условный шаг в `roles/nginx/tasks/main.yaml`** (`when: inventory_hostname in groups.gateways`), по образцу уже живущего там `simple_filesharing`: роль nginx подключена в `deploy-gate.yaml`, отдельная роль ради одного vhost избыточна. Задача раскладывает htpasswd (`ansible.builtin.htpasswd`, `/etc/nginx/sites/ai.auth`, owner nginx) и конфиг, уведомляет handler `reload nginx`; logrotate — по образцу `simple_proxy.yaml` (`nginx-ai`, отдельный postrotate с USR1).
3. **Креды в vault под `opencode_secrets.auth.login` / `opencode_secrets.auth.password`** — по образцу `factorio_secrets.auth.*`; плейбук gate уже грузит `vars/vault.yaml`. Значения (логин `sheridan`) вносит только пользователь через `tools/decrypt-vault.sh` → правка → `tools/encrypt-vault.sh`.
4. **Слушать внешние интерфейсы циклом как в `simple_proxy.conf.j2`** (ipv4 kis/rt + ipv6 he), плюс 80→301→https. Держим `map $http_upgrade $connection_upgrade` внутри своего conf — прод-практика gate показывает, что nginx переносит несколько идентичных map (4 файла уже живут).
5. **Upstream — literal `http://10.0.0.10:4096`.** Не `127.0.0.1` и не 10.0.0.1 (это сам gate); spc = `query('ship','ip',10)`. Хост запускает opencode вручную — параметр зафиксирован в спеке, расхождение проверят пост-деплой тесты.
6. **`Host $http_host` + стандартный набор `X-Forwarded-*`/`X-Real-IP`**, `proxy_pass_header` не чистит Authorization (в 1.19.6 он бэкенду не нужен, но и не мешает).

## Risks / Trade-offs

- Единственная защита от интернета — один basic-пароль; бэкенд без авторизации. → Пароль в vault, HTTPS; brute-force ограничивается только rate-limit'ом `web_external`; fail2ban-джейл остаётся необязательным follow-up.
- `external_rt_0` — PPPPoE с динамическим IP: после переподключения nginx слушает старый адрес до перезагрузки. → Повторяет поведение существующих vhost (grafana и др.), отдельная проблема всего паттерна, не этого изменения.
- UI opencode может генерировать абсолютные URL по своему hostname (`10.0.0.10:4096`) — часть функций ( pairing/QR ) может вести себя странно за прокси. → Проверить в пост-деплой тесте; при необходимости фикс вынесем в отдельный change.
- Пользователь перезапустит opencode с другим портом/hostname — прокси отвалится. → Зафиксировано в tasks как условие эксплуатации.
- SSE без `proxy_buffering off` дал бы задержки/обрезку событий. → В шаблоне буферизация выключена, таймауты 1h.

## Migration Plan

1. Пользователь вносит `opencode_secrets.*` в vault (decrypt → edit → encrypt, файл в git только `$ANSIBLE_VAULT`).
2. Правки bind defaults + nginx роли, `python3 -m tests.test_secret_policy`.
3. Check-прогоны (read-only): `ansible-playbook deploy-gate.yaml --limit gate --tags bind --check --diff --skip-tags packages` и аналогично `--tags nginx`.
4. Деплой — только пользователь: те же команды без `--check`.
5. Проверки: `dig ai.sheridan-home.ru`; `curl -i https://ai.sheridan-home.ru/` без кредов → 401, с кредом → 200; UI извне, SSE-события и WebSocket живые.
6. Rollback: убрать member из зоны и удалить `/etc/nginx/sites/ai.conf` + `ai.auth` на gate, `rndc reload` + reload nginx; vault-запись безвредна.
