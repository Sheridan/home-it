# Design

## Context

Мотивация — в proposal.md. Состояние, проверенное на хосте 2026-12-22 (read-only):

- **gate**: nginx отдаёт `*.sheridan-home.ru` (vhost `ai.sheridan-home.ru` → opencode web + CNAME-алиасы `www`/`files`/`grafana`/... из `roles/bind/defaults/main.yaml`). Пути сертификатов — `group_vars/all/ssl.yaml` → `/etc/letsencrypt/live/sheridan-home.ru/`.
- **certbot 5.5.0** установлен; две линии: `sheridan-home.ru` (wildcard, ECDSA, истёк 06.12.2026, публично отдаётся просроченным) и `cephos.live` (истекла 09.10.2026, домен мёртв). Обе: `authenticator = manual`, `installer = nginx`. Таймера/юнитов certbot нет, `renewal-hooks` пусты.
- **DNS**: gate BIND — master зоны `sheridan-home.ru` (шаблоны `domain.external.*`, `allow-update { none; }`). Делегация: 5 NS, из них 4 мертвы (REFUSED/timeout), живой только `ns` = сам gate (динамический PPPoE-IP).
- **Готовые паттерны repo**:
  - dyn_dns: TSIG-ключ генерируется на хосте (`tsig-keygen`, если нет файла) → `/etc/bind/dyn_dns.key`, include в `named.conf.j2`, `update-policy { grant dyn_dns. subdomain sheridan-home.local. AAAA; }`, `journal "dyn-..."` относительным именем → `/var/bind` (записуем named; `/var/bind/pri` named на запись нет — требование спеки `gate/dns`).
  - systemd_unit: `setup_timer` (logrotate — пример: `start_at` → OnCalendar + Persistent, oneshot-сервис).
  - package-manifest: роль только проверяет пакеты (`portage_state`), установка — через mcp-gentoo. `certbot`/`certbot-nginx` уже в манифесте `letsencrypt` и установлены; `nsupdate` предоставляет `net-dns/bind` (манифест роли bind).
- **Ограничения workflow** (AGENTS.md): check-first, apply только с разрешения оператора, точечный деплой по тегам; секреты — только vault (TSIG-ключ генерируется на хосте, поэтому правило не затрагивается); конфиги nginx — только из repo.

## Goals / Non-Goals

**Goals:**

- Безучастное продление `*.sheridan-home.ru` (DNS-01 через локальный BIND, таймер 2 р/сутки).
- Зачистка мёртвой линии `cephos.live` (сертификат + сиротский include BIND).
- Первичное продление истёкшего сертификата через новый механизм = тест механизма.
- Конфиг nginx остаётся на 100% под управлением repo-шаблонов.

**Non-Goals:**

- Чистка lame-делегации у реграратора (4 мертвых NS) — follow-up запись в TODO.md.
- Мониторинг истечения сертификатов — отдельная нить (обсуждение с оператором не начато).
- Управление `options-ssl-nginx.conf` / `ssl-dhparams.pem` из repo (кандидаты drift-реестра).
- Другие хосты: nginx с TLS живёт только на gate.

## Decisions

### D1. Расширяем существующую роль `letsencrypt`, а не заводим `certbot`

Роль-заглушка уже есть (манифест `app-crypt/certbot` + `app-crypt/certbot-nginx`, проверка через `portage/check_packages`), имя совпадает с layout'ом `/etc/letsencrypt`. Новая роль `certbot` продублировала бы манифест и расщепила бы владение одним и тем же каталогом. Роль сейчас не включена ни в один плейбук — подключаем в `deploy-gate.yaml` (тег `letsencrypt`).

### D2. DNS-01 через nsupdate-hooks в локальный BIND (manual plugin + hooks)

- Wildcard-сертификат = только DNS-01; HTTP-01 wildcard'ы не выпускает (весь scheme — `*.sheridan-home.ru` на CNAME-алиасы).
- Провайдерского DNS API нет: зона самохостящаяся (BIND master на gate).
- Manual-плагин certbot не продлевается автоматически без `--manual-auth-hook` (подтверждено документацией и community-опытом); hooks передаём **явно в команде таймера при каждом прогоне** — полагаться на персистентность manual-hooks в renewal-conf ненадёжно (community-кейсы, где ручная правка `auth_hook=` в conf не сработала).
- Hook-скрипты: auth — добавить `TXT _acme-challenge.<CERTBOT_DOMAIN>` (TTL 60) через nsupdate на 127.0.0.1 с TSIG-ключом, дождаться видимости записи (опрос dig @127.0.0.1, таймаут ~2 мин); cleanup — удалить TXT.
- Альтернативы: `acme.sh` (тот же nsupdate-механизм, выигрыша нет); делегирование `_acme-challenge` внешнему провайдеру (хирургия делегации — отклонено, см. Non-Goals).

### D3. TSIG-ключ генерируется на хосте по образцу dyn_dns

`tsig-keygen` (если файла нет) → `/etc/bind/acme.key` (id ключа `acme`), include в `named.conf.j2` рядом с `dyn_dns.key`. Секретов в repo/vault не появляется. Связка ролей по конвенции (letsencrypt генерирует — bind ссылается) уже установлена dyn_dns.

**Порядок ролей в `deploy-gate.yaml`: `letsencrypt` ПЕРЕД `bind`** — файл ключа должен существовать до появления include в named.conf, иначе named не стартанёт на свежем хосте. (dyn_dns стоит после bind — существующая хрупкость, не трогаем.)

### D4. `update-policy` с узким grant вместо `allow-update { none; }`

В `domain.external.zones.include.j2` (шаблон всех external-зон; сейчас единственная — `sheridan-home.ru`):

- grant ключу `acme` только на `_acme-challenge.<zone>` и только TXT (точное имя + тип; синтаксис grant сверяется `named-checkconf` при реализации);
- `journal "dyn-<zone через дефис>";` относительным именем → `/var/bind` (записуем named) — требование спеки `gate/dns` про журнал для update-policy-зон;
- `allow-update` убираем (исключительность с update-policy проверит named-checkconf).

Zone-файл остаётся статичным (рендерится из repo), TXT-записи — транзиентные, их потеря при перевыпуске зоны harmless.

**Развязка рендера (блок déploa, вскрыто верификацией 2026-12-22):** `deploy_zone.yaml` ставил zones.include под `when: zone_hosts.changed` — при неизменном hosts-файле изменения update-policy на хост не доезжают (check-run это показал: задача skipped). Задачи разделены: zones.include рендерится безусловно (волатильного контента нет, рендер идемпотентен), zone-файл с `epoch`-серийным — по-прежнему только при изменении hosts (guard сохранён, иначе named будет перезагружаться на каждом деплое).

### D5. Таймер через `systemd_unit/setup_timer`; reload nginx — через `renewal-hooks/deploy`

- `certbot-renew.timer`: OnCalendar `*-*-* 04,16:17` (2 р/сутки; формат сверен `systemd-analyze calendar` на gate 2026-12-22: список полных времён `04:17,16:43` systemd парсит некорректно, список часов `04,16:17` — валиден), `Persistent=true` (шаблон уже добавляет), oneshot-сервис — паттерн logrotate.
- Команда: `certbot renew --manual-auth-hook=/usr/local/bin/acme-dns-auth.sh --manual-cleanup-hook=/usr/local/bin/acme-dns-cleanup.sh`.
- Случайная задержка: при неинтерактивном запуске (нет TTY — как раз таймер) certbot перед продлением спит случайно 1–480 секунд (jitter для нагрузки LE) — для таймера это нормально и не отключаем; для ручных прогонов есть `--no-random-sleep-on-renew`.
- **Check-режим (вскрыто верификацией):** задача `systemd: state=restarted` («Включаем таймер») в `setup_timer` на новом таймере падает в check-режиме — юнит-файл не записан, systemd не находит сервис (`Could not find the requested service`). Добавлен guard `and not ansible_check_mode` (паттерн роли dyn_dns); в apply-режиме поведение не меняется.
- Reload nginx — скрипт в `/etc/letsencrypt/renewal-hooks/deploy/` (`systemctl reload nginx-daemon`): certbot нативно сканирует каталог после каждого успешного продления; избегает кавычкования команды в ExecStart. Юнит nginx на gate — `nginx-daemon` (replaces nginx), reload'им его.

### D6. Линия переходит на certonly (без installer'а)

`installer = nginx` в renewal-conf — риск: installer certbot'а перезаписывает server-block'и (drift от repo-шаблонов) и может дёргать несуществующий юнит `nginx` при reload. Миграция — разовая, при первичном продлении: убрать installer из линии (правка renewal-conf либо delete+перевыпуск `certonly` — конкретный способ решается на хосте по поведению certbot 5.5.0; после — проверить, что installer не воскрес). Перевыпуск обязан сохранить имя линии и набор идентификаторов: `--cert-name sheridan-home.ru -d '*.sheridan-home.ru'` — каталог `/etc/letsencrypt/live/sheridan-home.ru/` захардкожен в `group_vars/all/ssl.yaml`, а текущий сертификат покрывает только wildcard (apex в SAN отсутствует, проверено openssl 2026-12-22); расширение набора — не цель этого change'а. Перевыпуск истёкшего сертификата и есть тест механизма: `certbot renew` (истёкший = немедленный renewal) с hooks; верификация — `certbot certificates` (~90 дней), `openssl s_client` снаружи, пустой diff конфигов nginx, named принимает обновления.

### D7. Зачистка `cephos.live`

Домен не восстанавливается (решение оператора: регистратор дёшев не продаёт). Порядок: сначала убираем строку `include "/etc/bind/pri/cephos.live.zones.include";` из `named.conf.j2` (repo), затем на хосте удаляем файл include и запускаем `certbot delete --cert-name cephos.live`. Если удалить файл раньше, чем строку из named.conf — named не стартанёт. Legacy-ссылка `yandex2mqtt` на сертификат `sheridan-home.ru` игнорируем (роль в `legacy/`, не деплоится).

### D8. Пакеты не добавляем

`certbot`/`certbot-nginx` — в манифесте `letsencrypt`, установлены (роль проверяет по package-manifest). `nsupdate` принадлежит `net-dns/bind` (проверено `equery b` на gate) — манифест роли bind, на gate установлен. Отдельно декларировать `bind-tools` в манифесте letsencrypt не нужно: зависимость закрыта ролью bind, которая на gate выполняется раньше (порядок ролей — D3).

## Risks / Trade-offs

- [Lame-делегация: 4 из 5 NS мертвы → LE-валидация может попадать в REFUSED/timeout] → TXT-запись живёт до cleanup, certbot/LE ретраят; follow-up в TODO.md (чистка делегации). Если валидация окажется систематически нестабильной — чистка делегации становится обязательным следующим шагом.
- [Поведение `certbot renew` с manual-hooks из CLI на 5.5.0] → проверяется на первичном продлении; hooks передаются явно каждый прогон, независимо от персистентности в conf.
- [certbot может вернуть `installer = nginx` в conf после продления] → проверить conf после первичного продления; если вернулось — delete линии + перевыпуск certonly (rate-limit: 1 выпуск, лимит 5 дубликатов/неделю — безопасно).
- [TXT-запись видима только на живом NS (gate)] → LE опрашивает NS делегации; мертвые отдают REFUSED (не устаревшие данные), LE перебирает живые. Приемлемо до чистки делегации.
- [named не пишет в `/var/bind/pri` (zone-файл)] → идём по проверенному паттерну home.local: журнал в `/var/bind`, zone-файл статичен из repo.
- [Первичное продление — apply на хосте + внешние вызовы LE] → check-first + явное разрешение оператора (правила 2–3 AGENTS.md).

## Migration Plan

1. Repo-изменения (роли `letsencrypt`/`bind`, `deploy-gate.yaml`, `TODO.md`) — на хост не влияют.
2. Check-прогон: `ansible-playbook deploy-gate.yaml --limit gate --tags letsencrypt,bind --check --diff` (report оператору; DEPRECATION WARNING — в `DEPRECATION.md`).
3. Apply с разрешения оператора → ключ, hooks, deploy-hook, таймер, новый named.conf (update-policy + journal + include acme-ключа, без cephos-строки), reload named.
4. Верификация на хосте: named работает, `nsupdate` round-trip тестовая TXT (добавить/удалить), таймер enabled и виден в `systemctl list-timers`.
5. Зачистка `cephos.live`: удалить сиротский include на хосте, `certbot delete --cert-name cephos.live`.
6. Первичное продление `sheridan-home.ru` через механизм + верификация по сценариям спеки (новый срок, снаружи новый сертификат, конфиги nginx не changed).
7. Rollback: repo — `git revert` шаблонов bind + перевыкат тега bind; hooks/таймер безвредны сами по себе; удаление `cephos.live` — необратимо намеренно (домен мёртв).

## Open Questions

- Точный способ миграции installer'а (правка renewal-conf vs delete+перевыпуск) — решается в задачах первичного продления по факту поведения certbot; на спеки и состав задач не влияет.
- Конкретные минуты OnCalendar — косметика, фиксируется в задачах.