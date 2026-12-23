# Proposal

## Why

Журнал gate фактически volatile: `/var/log` — symlink на `/storage/hdd/var/log`, а этот диск монтируется юнитом `storage-hdd.mount` (fstab) на секунды позже старта `systemd-journald`. journald принимает решение volatile/persistent один раз на старте и после монтирования диска его не перепроверяет — в итоге журнал живёт только в RAM (`/run/log/journal`, ~3 МБ, минуты истории; `/var/log/journal` на HDD пуст с апреля 2024). Это корень потери аудита на gate (зафиксировано как follow-up №1 в change `gate-defense-hardening`) и делает семантику `findtime = 1d` у fail2ban фиктивной.

## What Changes

- `roles/journald`: новая переменная `journald.switch_after_mount` (по умолчанию пуста — поведение остальных хостов не меняется). Если задана, роль деплоит oneshot-юнит systemd: `Wants=`/`After=` указанного mount-юнита, `ConditionPathExists=/var/log/journal`, `ExecStart=journalctl --flush` — штатный механизм systemd, переносит runtime-журнал в `/var/log/journal` и переключает journald в persistent-режим после монтирования диска.
- `host_vars/gate`: `journald.switch_after_mount: storage-hdd.mount`.
- Журнал остаётся на HDD (`/var/log/journal` → `/storage/hdd/var/log/journal`): root — SSD (Kingston A400, занят на 88%), и по решению оператора логи на SSD не пишутся (resurs-ограничение).
- Без BREAKING: если диск не смонтирован, юнит пропускается — журнал остаётся volatile (не хуже текущего поведения), загрузка гейтвея не блокируется.

## Capabilities

### New Capabilities

- `gate/journald`: персистентность журнала гейта — журнал пишется на HDD и переживает перезагрузку; при недоступности диска-журнала деградация в volatile без влияния на загрузку.

### Modified Capabilities

- (нет — требования `gate/fail2ban` не меняются; фикс делает их существующую семантику systemd-backend/`findtime = 1d` фактически работающей)

## Impact

- `roles/journald` (defaults, tasks, новый шаблон юнита), `host_vars/gate` (новая переменная).
- Хост gate: новый oneshot-юнит; после применения journald переключается в persistent на живущей системе (история текущего runtime-журнала переносится `--flush`-ом); переживает ли она перезагрузку — подтверждается при следующем ребуте.
- Деплой по AGENTS.md: check-first → разрешение оператора → `ansible-playbook deploy-gate.yaml --limit gate --tags journald` → пост-проверка.
- Разблокирует follow-up из `gate-defense-hardening`: fail2ban-джейл per-source наказания за сканы по firewall-логам (возможим только при работающем журнале).