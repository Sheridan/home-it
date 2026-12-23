# Tasks

## 1. Repo: роль journald и переменные gate

- [x] 1.1 `roles/journald`: в `defaults/main.yaml` добавить `journald.switch_after_mount` (default — пустая строка); новый шаблон `templates/etc/systemd/system/switch-after-mount.service.j2` — oneshot-юнит по D1/D2 (`Type=oneshot`, `WantedBy=multi-user.target`, `Wants=`/`After=`/`Requires=` из переменной, `ConditionPathExists=/var/log/journal`, `ExecStart=/usr/bin/journalctl --flush`); в tasks — деплой юнита (`/etc/systemd/system/journald-switch-after-mount.service`, 0644, daemon-reload, enabled+started) только при `journald.switch_after_mount | length > 0` и удаление юнита (file absent + daemon-reload) при пустой переменной — откат по Migration Plan п.6. Проверка: `ansible-playbook deploy-gate.yaml --limit gate --tags journald --check --diff` показывает создание юнита с ожидаемым содержимым; `ansible-playbook --syntax-check deploy-gate.yaml` проходит.
<!--
1.1 verify (2026-12-23): check-run gate --check --diff — создание юнита с ожидаемым
содержимым (Wants/After/Requires=storage-hdd.mount, ConditionPathExists=/var/log/journal,
Type=oneshot, ExecStart=/usr/bin/journalctl --flush, WantedBy=multi-user.target);
syntax-check всех трёх плейбуков проходит (в выводе — предсуществующий template-parse
warning роли letsencrypt из незакоммиченного WIP letsencrypt-renewal, не связан).
-->
- [x] 1.2 `host_vars/gate/journald.yaml` (новый файл по образцу доменных файлов хоста): `journald.switch_after_mount: storage-hdd.mount`. Проверка: `ansible-inventory --host gate` показывает переменную; `python3 -m unittest discover -s tests -v` — зелёные.
<!--
1.2 verify (2026-12-23): обнаружено — host_vars ПОЛНОСТЬЮ ЗАМЕЩАЕТ дерево роли в
defaults (не мёржится): частичный файл уронил --check (journald.storage undefined
в journald.conf.j2). Файл переписан полным деревом по образцу host_vars/gate/grub2.yaml
(merged-vars-removal D7/P3): все ключи defaults + switch_after_mount: storage-hdd.mount.
ansible-inventory --host gate: switch_after_mount='storage-hdd.mount', storage.type=persistent,
sizes.system.max_filesystem_usage=512M; unittest 80/80 OK.
-->
- [x] 1.3 Хосты без переменной не затронуты (сценарий спеки `gate/journald`): check-run роли на хосте без переменной — задачи деплоя/удаления юнита не срабатывают. Проверка: `ansible-playbook deploy-linux-servers.yaml --limit ai --tags journald --check` — задачи юнита skipped, diff пуст (журнал ai уже persistent, поведение роли не изменилось).
<!--
1.3 verify (2026-12-23): решение оператора — ai не трогать, скоуп только gate;
исходная команда проверки невалидна (ai не входит в группу servers_linux —
плейбук нацелен только на cephos, они вне скоупа). Сценарий проверен симуляцией
на gate (read-only --check, -e полное дерево с switch_after_mount: '' —
/tmp/opencode/journald-sim-empty.yaml): Deploying/Enabling unit — skipping,
Removing unit — ok (no-op, файла нет), failed=0. Юнит на хосте без переменной
не устанавливается, поведение роли не изменилось.
-->
- [x] 1.4 Сохранить host-значения journald.conf на gate (решение оператора 2026-12-23, design D5): drifted-ключи `ForwardToConsole`/`ForwardToWall`/`MaxLevelSyslog`/`MaxLevelKMsg`/`MaxLevelConsole` — переменными в `roles/journald` (`journald.forward_to_console`, `journald.forward_to_wall`, `journald.max_level.{syslog,kmsg,console}`); defaults = исторические значения шаблона (рендер других хостов не меняется), `host_vars/gate/journald.yaml` = значения хоста. Проверка: повторный `--check --diff` на gate — diff содержит только новый юнит; задача conf — ok (no change); unittest — зелёные.
<!--
1.4 verify (2026-12-23): defaults — forward_to_console/forward_to_wall: yes,
max_level.{syslog,kmsg,console}: debug/notice/notice (исторические значения шаблона,
рендер других хостов не меняется); host_vars/gate — no/no + emerg/emerg/warning
(значения хоста, ручная подстройка 2026-07-18). Повторный check-run --check --diff:
задача conf ok (no change — рендер совпадает с хост-файлом байт-в-байт), diff —
только новый юнит; handler restart journald не срабатывает; unittest 80/80 OK;
syntax-check green.
-->

## 2. Предаплойная сверка на хосте (read-only)

- [x] 2.1 Сверка man-страницы `journalctl --flush` на gate (systemd 260): подтвердить семантику переноса runtime-журнала в `/var/log/journal` и переключения journald (D1); если семантика на 260 иная — до деплоя править `ExecStart` на fallback (`systemctl try-restart systemd-journald`) и обновить design/tasks. Проверка: вывод man на gate зафиксирован в комментарии к задаче; `ExecStart` шаблона соответствует выводу.
<!--
2.1 verify (2026-12-23, read-only на gate; systemd 260 (260.1)):
man 1 journalctl --flush: "Asks the journal daemon to flush any log data stored in
/run/log/journal/ into /var/log/journal/, if persistent storage is enabled. This call
does not return until the operation is complete. Note that this call is idempotent:
the data is only flushed from /run/log/journal/ into /var/log/journal/ once during
system runtime ..., and this command exits cleanly without executing any operation if
this has already happened. This command effectively guarantees that all data is flushed
to /var/log/journal/ at the time it returns." (Added in version 217)
man 1 journalctl --relinquish-var: "A subsequent call to --flush causes the log output
to switch back to /var/log/journal/, see above." — подтверждает, что --flush
переключает вывод журнала journald на /var/log/journal.
Вывод: семантика D1 на 260 подтверждена (перенос + переключение + идемпотентность —
см. также D2); ExecStart=/usr/bin/journalctl --flush соответствует; fallback
(try-restart) не требуется.
-->

## 3. Деплой и проверка на gate (AGENTS.md)

- [x] 3.1 Check-first: `ansible-playbook deploy-gate.yaml --limit gate --tags journald --check --diff` — результат доложить оператору. Проверка: check-прогон прошёл, diff содержит только ожидаемый юнит; `DEPRECATION WARNING` отсутствуют (иначе — запись в `DEPRECATION.md` по правилу 7).
<!--
3.1 verify (2026-12-23): первый check-прогон (failed=0; DEPRECATION WARNING нет)
выявил предсуществующий drift /etc/systemd/journald.conf на gate — ручная подстройка
2026-07-18 (ForwardToConsole/ForwardToWall/MaxLevelSyslog/MaxLevelKMsg/MaxLevelConsole:
no/no/emerg/emerg/warning против шаблона yes/yes/debug/notice/notice) + handler
restart journald. Доклад оператору → решение: сохранить host-значения (задача 1.4,
design D5) + явное разрешение на apply. Повторный check-прогон: ok=5 changed=1
failed=0 skipped=2, diff — только новый юнит с ожидаемым содержимым; DEPRECATION
WARNING отсутствуют (template-parse warning роли letsencrypt в начале вывода —
предсуществующий, из незакоммиченного WIP, не связан с тегом journald).
-->
- [x] 3.2 Apply с явного разрешения оператора: `ansible-playbook deploy-gate.yaml --limit gate --tags journald` — юнит отработает сразу, flush переключит journald на живой системе. Проверка: `systemctl status journald-switch-after-mount` — completed; `findmnt -T /var/log/journal` — источник `/dev/sdc1` (HDD); каталог `/var/log/journal/<machine-id>` непуст; `journalctl --disk-usage` сообщает объём в файловой системе; новые записи журнала попадают на диск.
<!--
3.2 verify (2026-12-23, apply по явному разрешению оператора): apply ok=6 changed=2
failed=0 skipped=1 (деплой юнита + enable/start; conf — ok, host-значения сохранены).
Пост-проверка (D4.2):
- journald-switch-after-mount: Result=success, ExecMainStatus=0, выход 18:23:08 MSK
  (oneshot completed; inactive (dead) после завершения — штатно без RemainAfterExit),
  UnitFileState=enabled;
- findmnt -T /var/log/journal → /storage/hdd ← /dev/sdc1 (btrfs, HDD);
- /var/log/journal/802efefc92ad9db1fd85b2405c2166f6/system.journal — 8M, mtime 18:23;
- journalctl --disk-usage: "Archived and active journals take up 8M in the file system";
- новые записи на диске: logger -t journald-persistent-test (18:23:18) виден в journalctl;
- история не потеряна при переключении: самая ранняя запись 18:16:40 (runtime-журнал
  флашнут полностью), /run/log/journal пуст;
- journald НЕ рестартован: ActiveEnterTimestamp=2026-09-27 17:34:40 (без окна потери);
  mtime /etc/systemd/journald.conf = 2026-07-18 (конфиг не тронут).
-->
- [ ] 3.3 Ребут-верификация (требование спеки «журнал переживает перезагрузку»): при естественном ребуте gate или отдельно с согласия оператора. Проверка: после ребута `journalctl` показывает записи, сделанные до ребута; `/var/log/journal/<machine-id>` непуст; юнит completed.
<!--
3.3 отложена решением оператора 2026-12-23: проверку выполнит позже (при следующем
ребуте gate). Change заархивирован по явной инструкции оператора до выполнения 3.3
(7/8); юнит enabled — на следующем ребуте отработает штатно после storage-hdd.mount.
-->

## Workflow follow-up

- Архивировать change после выполнения п.3.3 (ребут-верификация).
- Разблокированные этим фиксом follow-up из `gate-defense-hardening` (отдельные change'ы): fail2ban-джейл per-source наказания за сканы по firewall-логам.
- cephos-хосты — вне скоупа по решению оператора: не проверять и не трогать.