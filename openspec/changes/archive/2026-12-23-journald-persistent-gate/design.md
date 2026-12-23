# Design

## Context

Мотивация — в proposal.md. Факты с хоста (проверены read-only 2026-12-23), ограничивающие выбор:

- `/var/log` — symlink `→ /storage/hdd/var/log` (создан вручную 18.12.2022; fstab и symlink в repo не управляются). `/storage/hdd` = `/dev/sdc1` (btrfs, HDD Samsung 233G, свободно 244G), монтируется из fstab юнитом `storage-hdd.mount`.
- Root — `/dev/sdf` (Kingston A400 SSD 112G, занято 88%); sda/sdb/sdc — HDD. Логи на SSD не пишутся — решение оператора (ресурс записи), оно предопределяет место журнала.
- Замер гонки (бут 27.09.2026): boot 17:34:34 → `systemd-journald.service` 17:34:40 → `storage-hdd.mount` 17:34:42. В `After=` mount-юнита явно числится `systemd-journald.socket` — порядок штатный для fstab-монтирований (local-fs.target после sysinit).
- journald решает volatile/persistent один раз на старте (при `Storage=persistent` и отсутствующем `/var/log/journal` — fallback в `/run/log/journal`) и в рантайме не перепроверяет: три месяца аптайма — журнал volatile (~2.9 МБ, ~12 мин истории при churn'е firewall-дропов), `/var/log/journal/<machine-id>` пуст с апреля 2024.
- systemd на gate — 260. Штатный механизм переключения после появления каталога — `journalctl --flush` (переносит runtime-журнал в `/var/log/journal` и переключает journald; см. systemd/systemd#26223 и FAQ-разбор volatile→persistent). Точная семантика на 260 проверяется по man-странице на хосте до apply (стенд qemu исключён решением оператора).
- Аналогичный паттерн на других хостах не подтверждён: `ai` здоров (журнал на root, 62.6M persistent); cephos из скоупа исключены решением оператора.

## Goals / Non-Goals

**Goals:**
- Журнал gate персистентен на HDD и переживает перезагрузку (spec `gate/journald`).
- Механизм — opt-in переменная в `roles/journald`: хосты без переменной не меняют поведение.
- Проматывание переключения на живой системе сразу после apply (без ожидания ребута); ребут-верификация — при следующем ребуте.
- Безопасная деградация: диск не примонтирован → загрузка не блокируется, журнал остаётся volatile (не хуже текущего состояния).

**Non-Goals:**
- cephos и прочие хосты (решение оператора); миграция layout'а `/var/log` (вариант «настоящий /var/log на root» отклонён — журнал пошёл бы на SSD).
- Управление fstab/symlink'ом `/var/log` в repo (существующее ручное состояние не трогаем).
- qemu-стенд (исключён решением оператора).
- fail2ban-джейлы и прочие follow-up `gate-defense-hardening` — отдельными change'ами.

## Decisions

### D1. Механизм: oneshot-юнит после mount-юнита с `journalctl --flush`

Юнит `journald-switch-after-mount.service`: `Type=oneshot`, `WantedBy=multi-user.target`, `Requires=`/`After=` заданного mount-юнита, `ConditionPathExists=/var/log/journal`, `ExecStart=/usr/bin/journalctl --flush`.

Почему `--flush`, а не рестарт journald: по systemd#26223 голого рестарта для переключения может НЕ хватить (runtime-журнал не флашнут); `--flush` — штатный путь переключения, без рестарта сервиса и без окна потери логов. Fallback — `ExecStart=/usr/bin/systemctl try-restart systemd-journald` (сокет `systemd-journald.socket` живёт отдельно, окно <1 с) — применяется только если man-сверка покажет иную семантику на 260; решение до apply, правка артефактов до деплоя.

Отклонённые альтернативы:
- **Раннее монтирование** (initramfs или `x-systemd.before=systemd-journald.service`): при отказе sdc1 загрузка гейтвея блокируется/ломается; genkernel-initramfs host-fstab не обрабатывает. Риск загрузки не оправдан выгодами.
- **Журнал на root** (настоящий `/var/log` + symlink'и тяжёлых подкаталогов на HDD): против решения оператора (SSD) и трогает ручную раскладку 2022 года.
- **rsyslog/удалённый syslog в обход journald**: меняет аудит-цепочку, ломает journal-backend fail2ban (требование `gate/fail2ban`).

### D2. Гарантии: `Requires=` mount-юнита, а не только `After=`/`Wants=`

Пока диск не смонтирован, `/var/log/journal` разрешается в каталог на root, скрытый под монтированием (`/storage/hdd/var/log/journal` на нижней fs). Слепой flush в этом случае написал бы журнал на SSD. `Requires=<mount-unit>` не даёт юниту запуститься при неудачной активации монтирования; `ConditionPathExists=/var/log/journal` — второй дешёвый слой. Идемпотентность: повторный запуск `--flush` при уже persistent-журнале — no-op.

### D3. Переменная и размещение: `journald.switch_after_mount` в `roles/journald`, собственный шаблон юнита

Роль общая (deploy-gate, deploy-linux-servers, deploy-linux-workstations) → поведение включается переменной хоста; в `defaults` — пустое значение (юнит не деплоится), в `host_vars/gate` — `storage-hdd.mount`. Шаблон юнита — свой, в `roles/journald/templates/`: юнит — деталь конфигурации journald, роль самодостаточна и деплоится узко (`--tags journald`); house-роль `systemd_unit/setup_service` формально подошла бы (рендерит After/Requires/Wants), но тащит лишние поля шаблона (PIDFile и пр.) и связь с house-рольью ради 10 строк юнита.

### D4. Верификация без стенда: man-сверка → apply → пост-проверка на живом хосте

1. До apply — read-only сверка man-страницы `journalctl --flush` на gate (systemd 260): подтверждает семантику переноса+переключения; при расхождении — fallback из D1.
2. После apply — пост-проверка: юнит completed; `findmnt -T /var/log/journal` показывает HDD; `/var/log/journal/<machine-id>` не пуст; `journalctl --disk-usage` сообщает объём, занятый в файловой системе.
3. «Переживает ребут» (требование spec) — подтверждается при следующем ребуте гейта (естественном или отдельно с согласия оператора); до этого момента требование считается проверенным лишь на живую (п.2) + историей персистентного журнала.

### D5. Переменные ключи drifted journald.conf на gate (решение оператора 2026-12-23)

Check-first (3.1) выявил предсуществующий drift: `/etc/systemd/journald.conf` на gate вручную настроен 2026-07-18 (mtime хост-файла; ручная подстройка вне repo) — `ForwardToConsole=no`, `ForwardToWall=no`, `MaxLevelSyslog=emerg`, `MaxLevelKMsg=emerg`, `MaxLevelConsole=warning` против hardcoded-значений шаблона `yes/yes/debug/notice/notice`. Apply с `--tags journald` затронул бы этот конфиг (reconciliation к шаблону + рестарт journald).

Решение оператора — **сохранить host-значения**: 5 drifted-ключей становятся переменными роли (`journald.forward_to_console`, `journald.forward_to_wall`, `journald.max_level.{syslog,kmsg,console}`; задача 1.4):

- defaults = исторические значения шаблона (`yes/yes/debug/notice/notice`) → рендер на остальных хостах не меняется;
- `host_vars/gate/journald.yaml` = значения хоста (`no/no/emerg/emerg/warning`) → conf на gate рендерится байт-в-байт как текущий: задача conf — ok (no change), handler `restart journald` не срабатывает, поведение логирования гейта не меняется;
- остальные ключи шаблона остаются hardcoded (drift по ним не выявлен);
- fork-ветки не создаются: это минимальное расширение скоупа этого change (подтверждено оператором), фиксируется задачей 1.4.

## Risks / Trade-offs

- [`--flush` на systemd 260 переключает иначе, чем ожидалось] → man-сверка до apply (D4); fallback try-restart (D1); худший случай — остаёмся volatile, регрессии нет.
- [Flush попал бы в нижележащий каталог на SSD при неактивном монтировании] → `Requires=` + `ConditionPathExists` (D2); пост-проверка `findmnt` подтверждает место журнала.
- [Окно потери логов при fallback-рестарте] → <1 с, сокет буферизует; приемлемо.
- [Рост журнала на HDD] → кап `SystemMaxUse=512M` (journald vacuum), свободно 244G; HDD уже несёт named/nginx/tor-логи.
- [Reboot-верификация отложена] → пост-проверка на живую сразу после apply; ребут — при следующей возможности с согласия оператора.
- [Фикс зависит от ручного состояния хоста (symlink `/var/log`, fstab) вне repo] → если раскладку когда-то уберут, юнит станет no-op (безвредно); зафиксировано в Context как известное ограничение.

## Migration Plan

1. Repo: `roles/journald` (defaults + шаблон юнита + tasks) и `host_vars/gate`; `openspec validate`.
2. Man-сверка `journalctl --flush` на gate (read-only); при необходимости — правка ExecStart/fallback до деплоя.
3. Check-first: `ansible-playbook deploy-gate.yaml --limit gate --tags journald --check --diff` → доклад оператору.
4. Разрешение оператора → apply (юнит отработает сразу: flush переключит journald на живой системе) → пост-проверка по D4.2.
5. Ребут (естественный/с согласия) → проверка доступности истории журнала до ребута (D4.3), отметка в tasks.
6. Откат: переменная хоста → пусто, передеплой роли (юнит удалится), либо вручную `rm /etc/systemd/system/journald-switch-after-mount.service && systemctl daemon-reload`; journald вернётся в volatile-поведение как было.