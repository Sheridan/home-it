# Tasks

Границы: задачи 1–6 — repo-side (без мутаций хостов, кроме read-only инспекции); задачи 7 — фазы apply на живых хостах, каждая только с check-first и явным разрешением оператора (AGENTS.md). qemu-жизненный цикл — самостоятельные скрипты, не плейбуки.

## 1. Переезд тестов и точечные правки репозитория

- [x] 1.1 Перенести `tests/test_*.py` (4 модуля: secret_policy, portage_state, package_manifest, vars_layout) в `tests/modules/` + добавить `tests/modules/__init__.py`; обновить `hooks/pre-commit` (путь `tests.modules.test_secret_policy`) и упоминания в `AGENTS.md`. Проверка: `python3 -m tests.modules.test_secret_policy` проходит; `python3 -m unittest discover -s tests -v` находит все 4 модуля; хук pre-commit срабатывает на тестовом коммите с зашифрованным vault
- [x] 1.2 Добавить `.qemu/` в `.gitignore`. Проверка: `git check-ignore -v .qemu/test` возвращает правило; `git status` не показывает `.qemu/`
- [x] 1.3 В `host_vars/ai/` зафиксировать `ansible_user: root` (на ai нет пользователя sheridan; root-ключ spc в authorized_keys; ssh от sheridan@ai — тупик, проверено 2026-12-22). Проверка: `ansible ai -m ping` успешен
- [x] 1.4 Снять read-only серийники загрузочных флешек spc и gate (`lsblk -o NAME,SERIAL,SIZE,TRAN`) и занести в `host_vars/<host>/` (у ai серийники уже зафиксированы в AI/ai/kernel.md §2 — перенести в host_vars). Проверка: в vars есть по 2 серийника на хост, сверены с выводом lsblk

## 2. Переменные kernel для хостов

- [x] 2.1 Определить и задокументировать схему per-host kernel-переменных: фрагмент/файл конфига, `hardware.video` → политика NOUVEAU, список out-of-tree модулей (ai: nvidia-drivers + gpu-unlock; spc: nvidia-drivers; gate: —), ESP-серийники, размер ESP, спец-записи cfg (ai: `module_blacklist=gpu_unlock`). Проверка: схема описана в `roles/kernel/defaults/` (или README роли), consumed переменными в host_vars всех четырёх хостов
- [x] 2.2 Занести в host_vars параметры загрузочной схемы: путь /boot (результат T7 будет внесён отдельной правкой после qemu), grub-opts уже живут в `grub2.kernel.options` — не дублировать. Проверка: `ansible-inventory --host <host>` показывает новые переменные без коллизий с grub2.*

## 3. Роль kernel v2 (repo-side разработка)

- [x] 3.1 Layout конфигов: `roles/kernel/defconfig/<host>.config` (полные нормализованные конфиги: сортировка Kconfig, исключение volatile-символов типа BUILD_SALT) + скрипт нормализации. Проверка: нормализация идемпотентна (два прогона → идентичный вывод); initial-конфиги ai/spc/gate сняты с живых хостов read-only, нормализованы и закоммичены (read-only сбор: `cat /usr/src/linux/.config` / `/boot/config-*`)
- [x] 3.2 Процедура bootstrap per-host: localyesconfig с живой системы + чистка (LOCALVERSION="", debug off, `CC_OPTIMIZE_FOR_PERFORMANCE=y`) + hw-аудит (lspci/lscpu/активные драйверы → чек-лист =y) → коммит в git. Проверка: bootstrap-скрипт проходит shellcheck; пилотный прогон bootstrap на qemu-госте (когда полигон готов — интеграция в 5.3) и/или dry-run на ai с записью результата в журнал
- [x] 3.3 Dracut-конфиги под управлением роли: per-host `dracut.conf.d` шаблоны (hostonly-режим, `add_drivers`/`force_drivers`, `early_microcode`, каталог microcode), миграция gate с genkernel — prepare tasks (установка dracut, отключение genkernel-хуков). Проверка: `ansible-playbook --check --diff --limit <host> --tags kernel` показывает ожидаемые диффы на spc/ai/gate (apply — в фазах 7)
- [x] 3.4 Скрипт сборки v2 (деплой роли в /usr/local/sbin или /usr/src): make → modules_install → dracut → retention N=2 с buildstamp-именами → sha256-гейты (дерево==/boot==ESP-копии после синка) → sanity-гейт размера initramfs [1МБ, 512МБ]. Проверка: shellcheck; тест retention-логики на фиктивном каталоге (bash-тест: создание фиктивных vmlinuz/initramfs, прогон retention, проверка что останутся N=2+safety и ничего лишнего)
- [x] 3.5 Чек-лист built-in: задача роли, проверяющая `scripts/config --state` по списку критичных символов (BTRFS_FS, SATA_AHCI, NVME_CORE, NIC хоста, USB_XHCI), NOUVEAU-политику по `hardware.video`, и отсутствие out-of-tree в =y. Проверка: на намеренно испорченной копии конфига (scratch) проверка падает с внятным отчётом; на нормальном конфиге ai/spc/gate — проходит (прогон против снятых read-only конфигов, без apply на хост)
- [x] 3.6 Пересборка out-of-tree модулей: per-host список → emerge через mcp-gentoo (шаг workflow [5]); роль только фиксирует expectation (какие модули должны быть под новое ядро). Проверка: expectation-переменная согласована с host_vars (ai: nvidia-drivers, gpu-unlock; spc: nvidia-drivers)

## 4. Загрузочная схема: grub-цепочка, ESP-синк, retention (repo-side разработка)

- [x] 4.1 Шаблон генерируемого grub.cfg: записи main(btrfs) → esp-fb → safety → спец-варианты per-host; `recordfail` + grubenv; GRUB_TERMINAL с serial-вариантом (только qemu-рендер). Проверка: рендер шаблона для ai/spc/gate на тестовых переменных; `grub-script-check` на каждом рендере проходит (grub-утилиты есть на spc)
- [x] 4.2 Задача/скрипт ESP-синхронизации: резолв флешек по by-id из host_vars, mount по очереди, rsync копий kernel+initramfs, ротация safety-копий (не перезаписывать до валидности), `diff -r` ESP#1↔#2, sha256-сверка с /boot, umount. Проверка: shellcheck; dry-run режим печатит план без мутаций; прогон на qemu-госте (интеграция 5.x)
- [x] 4.3 Retention/чистка ядер и .bak-кладбища: управляемое удаление старых артефактов по политике N=2+safety, никогда — safety и текущее ядро. Проверка: bash-тест на фиктивном /boot-каталоге (как в 3.4) + реальный прогон чистки на spc — в фазе 7.2 после подтверждения оператора

## 5. qemu-полигон tests/qemu

- [x] 5.1 Каркас: `tests/qemu/topologies/{ai,spc,gate}.yaml` (прошивка ovmf/seabios, пул 2–3 диска raid1, флешки с серийниками QTST-*, 6 ядер/8 ГБ, livecd ref URL+sha) + `scripts/lib/` с `require_qemu()`/`require_host()`. Проверка (unit, на реальном хосте): запуск гостевого guard-скрипта на spc немедленно падает с «Этот скрипт предназначен для запуска внутри qemu»; `require_host()` на spc проходит
  - Статус 2026-12-23 (pass сверки 5.x): выполнено. Топологии на месте: ai/spc — ovmf, gate — seabios; 6 CPU/8192 МБ, пул 2×raid1 QTST-POOL, 2 флешки QTST-FLASH, livecd+stage3 URL/sha256, hostfwd-диапазон; divergences от прода документированы в комментариях ai.yaml (D9) и README. `lib/guards.sh`: require_qemu/require_host/assert_test_disk/find_disk_by_serial. Проверка по критерию задачи (2026-12-23): на spc (read-only ssh через stdin-пайп, без записи файлов) `require_qemu` немедленно падает с «Этот скрипт предназначен для запуска внутри qemu (отказ: sys_vendor=To Be Filled By O.E.M., detect-virt=none…)»; `require_host` на spc — PASS; на рабочей станции (реальное железо, detect-virt=none) — тот же отказ/PASS. `/dev/sdX` во скриптах полигона не используется (D8 — резолв по серийнику).
- [x] 5.2 `fetch-livecd.sh`: скачивание gentoo livecd ISO по URL+sha из топологии в `.qemu/iso/`. Проверка: скрипт качает и сверяет sha; повторный запуск не перекачивает
  - Статус 2026-12-23 (pass сверки 5.x): выполнено. Скачивание по URL+sha256 из топологии в `.qemu/iso/`; sha сверяется до `mv`; несовпадение → перекачка; повторный запуск не перекачивает; `require_host` внутри. Проверка: livecd+stage3 (ref 20261220T170102Z) скачаны при bake; re-run 2026-12-23 — оба файла «ok (уже скачан, sha256 совпал)», rc=0.
- [x] 5.3 `bake.sh`: старт с livecd → разметка → btrfs raid1 → stage3 → chroot → базовая установка (по рецепту install-gentoo.md) → полная сборка ядра (KVM) → dracut → grub на обе флешки → `manifest.yaml` (версии, sha256, серийники, состояние subvol) → базы RO. Guest-шаги — скрипты из `tests/qemu/guest/` с `require_qemu()` + allowlist QTST-серийников, доставка tools-vdisk'ом. Проверка: bake для UEFI-топологии завершается, гость грузится (serial.log содержит приглашение shell), sha256 в manifest совпадает с файлами баз; bake для BIOS-топологии — грузится и с SeaBIOS
  - Статус 2026-12-23 (pass сверки 5.x): **закрыта как перенесённая (разбивка change по хостам, решение оператора 2026-12-23)**. **UEFI-ветка выполнена**: bake ai завершён (базы `.qemu/bases/ai` + manifest: версии, sha256, QTST-серийники, subvol; базы RO), гость грузится (матрица #7, ROLE 5.6, PILOT run3), guest-скрипты с guards + tools-vdisk. **При сверке найден и починен баг bake**: sha256 manifest считались ДО финального flush qcow2 процессом qemu (`system_powerdown` асинхронен, bake-drive.py выхода не ждал — комментарий врали) → stale sha256 flash-дисков (pool-дискам не попало); фикс: шаг 6b в bake.sh — ожидание смерти qemu-pid перед sha-сверкой (+1s на добивание flush), поправлен комментарий bake-drive.py; manifest обновлён по факту — все 4 диска проходят `sha256sum -c` (.qemu gitignored — локальные данные, инцидент задокументирован здесь). **BIOS-ветка (gate/SeaBIOS) перенесена в change `kernel-update-rollout-gate`** (tasks 1.1–1.4: bake BIOS + матрица + placement core.img; привязка к 7.3 сохранена).
- [x] 5.4 `run.sh <test-id>`: фабрика overlay из баз → qemu (serial.sock, qmp.sock, serial.log, hostfwd-ssh) → генерация inventory в `.qemu/runs/<id>/inventory.ini` (гость по localhost:port) → выполнение сценария → report.json → clean.sh (откат = удаление overlay). Проверка: прогон-пустышка стартует гостя, `ansible -i .qemu/runs/<id>/inventory.ini <guest> -m ping` успешен, `clean.sh` возвращает систему в состояние баз (sha256 overlay-файлов удалены, следующий run идентичен)
  - Статус 2026-12-23 (pass сверки 5.x): выполнено — подтверждено боевыми прогонами (сильнее пустышки): run.sh строит overlay из баз → qemu (serial.sock/qmp.sock/serial.log, hostfwd-ssh из диапазона топологии, отказ старта при существующем run-dir) → inventory.ini → сценарий → report.json. Доказательства: матрица #7 (T1–T8), ROLE 5.6, PILOT run3 (report.json status=pass; ansible-прогон роли kernel по сгенерированному inventory — сильнее `-m ping`; QMP system_reset-ребут; артефакты в run-dir). clean.sh: «прогон PILOT удалён (базы не тронуты)» — overlay-файлы удаляются, базы переиспользуются последующими прогонами без перепёка.
- [x] 5.5 Сценарии матрицы T1–T6, T8 как scripts сценарии (T7 — см. 5.7): T1 штатное обновление; T2 поломка main-записи → fallback ESP; T3 panic → recordfail → safety; T4 отвязка флешки через QMP → загрузка со второй; T5 отвязка диска пула → raid1 degraded грузит; T6 серия из 3 обновлений → retention+safety валидна; T8 livecd-загрузка → serial-диагностика → chroot-фикс. Проверка: `matrix.sh` прогоняет все сценарии на UEFI-топологии, report.json зелёный; serial.log каждого сценария сохраняет артефакты для разбора
  - Статус 2026-12-23: **закрыта как перенесённая (разбивка change по хостам, решение оператора 2026-12-23)**. T1 T2 T3 T4 T6 T8 — ЗЕЛЁНЫЕ (матрица #7, база hostonly=no, buildstamp 2026_12_23-08_49_48; фикс by-uuid-гонки — commit 1098b23). **T5 перенесён в change `kernel-degraded-boot`** (degraded-пакет: rootflags `degraded` + cmdline-override + `rd.timeout`; решение оператора 2026-12-23 — «записать и идти дальше»). T5 был детерминированно блокирован (FAIL rc=124, 3/3 прогона) двумя «стенами» (diag 2026-12-23: rd.break-шелл initrd + host loop-тесты): (1) systemd device-unit `dev-disk-by\x2duuid-<пул>.device` застревает в `inactive dead` при единственном (degraded) диске пула — symlink существует и валиден, blkid/монтирование работают, но юнит не plug'ится ни одним проверенным средством (`udevadm trigger --action=add/change`, `systemctl restart` — «not applicable for device unit», sysfs-uevent — ядро отвергает -22); в норме (2 диска пула) юнит срабатывает после скана второго устройства; systemd вообще не видит пул-диск (нет by-id-ata/by-path юнитов для QTST-POOL-0, в отличие от ESP-дисков). (2) монтирование degraded btrfs требует `-o degraded`: в `rootflags=subvol=root` его нет → `BTRFS error: failed to read chunk tree: -2 / open_ctree failed: -2`; dracut сам флаг не добавляет. Прод-импликация — см. Workflow follow-up (degraded-boot)
  - Уточнение 2026-12-23 (diag5e–l, после ре-прогона PILOT): root cause «стены 1» НАЙДЕН — это не «systemd не видит пул-диск»: `64-btrfs.rules` (btrfs-progs) sticky-ит `SYSTEMD_READY=0` в udev db, когда `BTRFS_IOC_DEVICES_READY` (kernel: скан устройства + `num_devices == total_devices`) проигрывает гонку со сканом соседнего диска пула; на degraded-пуле чек падает детерминированно (диска физически нет). Правило никогда не снимает флаг (при `SYSTEMD_READY=="0"` пропускает ре-чек), а systemd `src/core/device.c` (`DEVICE_BUSY_NOT_READY`) считает диск busy → device-unit не plug'ится → вечный hang. Механизм работает И для здорового пула (интермиттирующая гонка, ~1 из ~12 ребутов — matrix7/PILOT-зелёные были отчасти удачей), И для degraded (детерминированно). Фикс — `70-btrfs-recheck.rules` (роль kernel; README «udev-правило»): ре-чек + запись текущей истины на каждом событии; механизм верифицирован diag5l (правило в initrd, `SYSTEMD_READY=1` на change-событиях, штатная загрузка целая).
- [x] 5.6 Прогон ролей/плейбуков на госте через генеримый inventory (ansible — consumer полигона; inventory.ini репозитория не трогается): задача/скрипт, применяющий роль kernel v2 к запечённому гостю. Проверка: роль применяется к гостю, `--check` и apply без ошибок; деплой-плейбуки репозитория не изменились (git diff пуст для play*.yaml)
  - Итог 2026-12-23 (qemu-полигон, база hostonly=no, сценарий `scenarios/ROLE.sh` + плейбук `tests/qemu/playbooks/guest-kernel.yaml`, vars `tests/qemu/vars/guest.yaml`): check-first `--check --diff` rc=0/failed=0 → apply ok=14 changed=4 failed=0 → верификация (4 скрипта роли в /usr/local/sbin, expectation-файл, dracut-конфиг 99-home-it.conf, built-in чек-лист на конфиге гостя) — все PASS → идемпотентность (второй apply changed=0). Деплой-плейбуки репозитория не тронуты (git diff пуст для play*.yaml/deploy-*.yaml).
  - Вскрыт и починен латентный баг роли: `kernel-check-builtins.sh` отвергал пустой список `--forbid-y` (`${2:?...}` → `${2-}`); у гостя `forbid_y: []` (нет out-of-tree) — apply падал на пустом списке (`--forbid-y требует список`, rc=2). `--check` «проходил», т.к. command-задачи в check-режиме пропускаются. Прод-хосты (непустой forbid_y: nvidia/gpu_unlock) не затронуты.
- [x] 5.7 T7: эксперимент GRUB↔btrfs-subvol — три кандидата (a: верхнеуровневый подтом boot; b: путь /root/boot; c: set-default 256) на multi-device raid1 (по возможности с block-group-tree). Проверка: зафиксирован победитель по критерию «GRUB reliably видит ядро с FS-tree без скрытых состояний»; результат внесён в design.md (апендикс) и host_vars (правка 2.2)
  - Итог 2026-12-23 (qemu-полигон, база hostonly=no): a=boot-ok, b=boot-ok, c=boot-fail (esp-fb; GRUB игнорирует default-subvol — ожидаемо). Победитель по критерию D2 + предпочтению — **(a)** верхнеуровневый boot-подтом (GRUB всегда видит /boot с FS-tree, без скрытых состояний); (a) не капризничала на RAID1 → (b) — подтверждённый рабочий запасной (текущая схема базы/прода). block-group-tree не протестирован (на базе нет). Результат: design.md Апендикс A + host_vars/ai (правка 2.2) + roles/kernel/README.md. Миграция прода на (a) — фаза 7 по хостам (D2). Артефакт: `.qemu/runs/T7/t7-results.txt`

## 6. Скилл kernel-update

- [x] 6.1 `.opencode/skills/kernel-update/SKILL.md`: workflow [0]–[8] с границами (MCP — пакеты; repo+Ansible — конфиги; сборка по ssh в рамках разрешения скилла; перезагрузка — только с явного согласия), гейты валидности (sha256 tree==/boot==ESP, initramfs sanity, out-of-tree rebuild, grub cfg check), пост-ребутный чек-лист (uname, sha256, microcode early, dmesg, модули, btrfs stats, сервисы с GPU-окном, сеть/chrony), правила by-id, journal-формат. Проверка: скилл загружается opencode; dry-run walkthrough на spc доходит до шага [1] в check-режиме и корректно останавливается на запросе разрешения
- [x] 6.2 Журнал прогонов: `doc/kernel-history/` + `TEMPLATE.md` (дата, хост, тип, основание, инструменты, шаги, гейты, чек-лист, статус, откат). Проверка: каталог и шаблон на месте; первый реальный журнал появится при пилоте скилла (фаза 7)
- [x] 6.3 Поглотить наработки AI/ai: требования kernel.md §1–§9 и чек-листы history-доков (инцидент 19–20.12: main-путь проверки, built-in-nouveau-грабля, GPU-окно после FLR, USE -X -tools у nvidia) — как references скилла и как вход в чек-листы. Проверка: каждый пункт инцидента маппится на правило/проверку в скилле или specs (сверочная таблица в SKILL.md или reference-файле)

## 7. Фазы на живых хостах (каждая: check-first → доклад оператору → разрешение → apply → пост-валидность → журнал)

> **Перенесено 2026-12-23 (разбивка change по количеству хостов, решение оператора):**
> фазы вынесены в отдельные per-host changes — `kernel-update-rollout-ai` (7.1),
> `kernel-update-rollout-spc` (7.2), `kernel-update-rollout-gate` (7.3 + BIOS-ветка
> 5.3), `kernel-update-rollout-eee-linux` (7.4). Задачи ниже закрыты как перенесённые.

- [x] 7.1 Пилот скилла на ai (канареечный, уже ближе всех к целевой схеме): выкатка роли kernel v2 + генерируемый cfg вместо рукописного; проверка main-пути загрузки после ребута (согласие оператора; T7-итог применён); retention-чистка .bak. Проверка: пост-ребутный чек-лист зелёный, журнал в doc/kernel-history/, sha256 работающего ядра == /boot == ESP
  - Перенесено в change `kernel-update-rollout-ai` (2026-12-23); tasks того change развёрнуты из этой задачи.
- [x] 7.2 spc: чистка /boot и /usr/src по retention (кладбище ~30 ядер, скрипты-сарай), унификация имён (buildstamp, LOCALVERSION=""), миграция grub на генерируемую цепочку, удаление ручных sync-скриптов. Проверка: матрица T1–T6/T8 зелёная на UEFI-топологии (предусловие), пост-ребутный чек-лист зелёный, журнал
  - Перенесено в change `kernel-update-rollout-spc` (2026-12-23); добавлена задача absorption рукописного `/etc/dracut.conf` spc в drop-in роли.
- [x] 7.3 gate (самая рискованная, BIOS-ветка, оператор «у монитора»): placement core.img по итогам qemu-BIOS-эмуляции; миграция ext2 /boot → btrfs; genkernel → dracut; проверка, хватает ли места на ESP 1.9G под копии+retention (при нехватке — замена флешки/ретенция N=1); генерируемый cfg. Проверка: BIOS-топология в qemu зелёная (T1–T6, T8), замер места на ESP сделан до apply, пост-ребутный чек-лист зелёный, журнал
  - Перенесено в change `kernel-update-rollout-gate` (2026-12-23); BIOS-ветка полигона (прежнее 5.3) включена tasks 1.1–1.4 того change.
- [x] 7.4 eee-linux (когда будет online): read-only инспекция топологии → занести в host_vars → тот же цикл. Проверка: топология зафиксирована в host_vars; пост-ребутный чек-лист зелёный, журнал
  - Перенесено в change `kernel-update-rollout-eee-linux` (2026-12-23; хост оффлайн — change-заготовка под триггер «хост online»).

## 8. Интеграционная проверка

- [x] 8.1 End-to-end пилот: полный прогон скилла kernel-update на qemu-госте (T1-пайплайн: роль → MCP-emerge sources (или его эмуляция в полигоне) → тюнинг → сборка → гейты → «ребут» → чек-лист) с журналом. Проверка: report.json + журнал прогона зелёные; ни одного обращения к дискам/сети хоста вне `.qemu/` (осознанно проверено: lsof/мониторинг во время прогона)
  - Статус 2026-12-23: выполнено (прогон №3, report.json status=pass 14:28:30; журнал — `doc/kernel-history/2026-12-23-qemu-guest-pilot-kernel-update-e2e.md`). Прогон №2 завис на гонке загрузки Wall-1 (root cause + фикс `70-btrfs-recheck.rules`, commit `797a09b`; механизм верифицирован diag5l — детали в журнале, раздел «Находки»). Изоляция подтверждена: qemu держит только `.qemu/` + `/dev/kvm` + OVMF (ro) + slirp. Оговорки: ESP-синк эмулирован (esp-sync.sh); tuning [3]/[4] — конфиг bake + olddefconfig; чек-лист [7] адаптирован для ВМ (нет GPU/nvidia/microcode-early).
- [x] 8.2 Финальная валидация: `openspec validate kernel-update-automation --strict`; `python3 -m unittest discover -s tests -v`; `python3 -m tests.modules.test_secret_policy`. Проверка: все команды зелёные
  - Статус 2026-12-23: выполнено — `openspec validate --strict`: «Change 'kernel-update-automation' is valid» (rc=0); unittest: Ran 80 tests — OK; secret policy: rc=0.

## Workflow follow-up

- Транспорт выкатки на ai: `deploy-ai.yaml` создан (2026-12-22, решение
  оператора); для 7.1 — `--check --diff --limit ai --tags kernel` → разрешение → apply.
  → change `kernel-update-rollout-ai` (2026-12-23).

- После archive change: обвести архив в openspec/changes/archive, обновить system-specs (sync) — по скиллу openspec-archive-change
- Удалить/пометить устаревшие ad-hoc скрипты в /usr/src на живых хостах — только после успешных фаз 7.x (не раньше)
- Eee-linux: когда хост появится в сети — фаза 7.4 → change `kernel-update-rollout-eee-linux` (2026-12-23).

- **degraded-boot уязвимость (найдено при diag T5, 2026-12-23; решение оператора
  2026-12-23 — записать и идти дальше, не чинить в этом change):** → **перенесено
  в change `kernel-degraded-boot` (создан 2026-12-23, разбивка change по хостам);
  запись ниже — историческая справка diag**: прод-хост с
  мёртвым/отвязанным диском пула НЕ загрузится после ребута — две независимые
  стены. (1) systemd device-unit для by-uuid root застревает `inactive dead` при
  единственном диске пула (не plug'ится `udevadm trigger add/change`,
  `systemctl restart`, sysfs-uevent; в норме срабатывает после скана 2-го диска
  пула; systemd не видит пул-диск — нет by-id/by-path юнитов). (2) `rootflags`
  лишён `degraded` → degraded btrfs mount падает (`open_ctree failed: -2`);
  dracut флаг сам не добавляет. Фикс стены (2) проверен на host: добавление
  `degraded` в rootflags безвреден для целой ФС (монтируется OK) — но не применён
  (решение: отдельная работа). Детали — заметка в 5.5. T5 в
  матрице остаётся красным (блокирован); зелёная матрица-минус-T5 (предусловие
  миграции для ai-топологии) достигнута (матрица #7).
  **Обновление 2026-12-23 (diag5e–l): root cause стены (1) найден; для здорового
  кейса починен.** Механизм: `64-btrfs.rules` sticky-ит `SYSTEMD_READY=0` в udev
  db (чек `BTRFS_IOC_DEVICES_READY` — kernel `fs/btrfs/super.c`: скан устройства
  + `num_devices == total_devices` — проигрывает гонку со сканом соседнего диска
  пула; на degraded падает детерминированно — диска нет), правило флаг никогда
  не снимает, а systemd (`src/core/device.c`, `DEVICE_BUSY_NOT_READY`) не plug'ит
  device-unit → вечный hang без emergency-фолбэка (`JobTimeoutSec=infinity`).
  Тот же механизм интермиттирует и на ЗДОРОВОМ пуле (~1 из ~12 ребутов; прежний
  «фикс» hostonly=no лишь снизил частоту — matrix7/PILOT-зелёные были отчасти
  удачей). Фикс: `70-btrfs-recheck.rules` (роль kernel — ре-чек + запись текущей
  истины на каждом событии; dracut подхватывает автоматически; механизм
  верифицирован diag5l; для 2-дискового пула «оба застряли» невозможен — второй
  чек всегда ready → ре-триггер из `64-btrfs.rules:15`). **Не починено (отдельная
  работа):** degraded-кейс — чек честно вернёт 0 (диска нет), hang остаётся;
  опция перевести hang в чистый отказ: `rd.timeout=<N>` (JobTimeoutSec →
  «Timed out waiting for device» → emergency + rdsosreport) — на решение
  оператора. Стена (2) (rootflags `degraded`) — без изменений.