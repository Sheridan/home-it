# 2026-12-23 — qemu-guest — end-to-end пилот kernel-update (задача 8.1)

## Сводка

| поле | значение |
|---|---|
| Дата | 2026-12-23 |
| Хост | qemu-гость (полигон `tests/qemu`, топология `ai`; не прод-хост) |
| Тип | обновление ядра (end-to-end пилот скилла `kernel-update` на госте) |
| Основание | оператор; openspec change `kernel-update-automation`, задача 8.1 |
| Статус | успех (прогон №3; прогон №2 завис на гонке загрузки — см. «Находки») |
| Ядро | `6.18.68-gentoo` (bake buildstamp 2026_12_23-08_49_48) → `6.18.68-gentoo` (buildstamp 2026_12_23-11_25_11) |

## Инструменты

- mcp-gentoo: не использовался — источники эмулированы в полигоне ([2] sources = /usr/src/linux из базы/bake)
- ansible: роль `kernel` v2 — check-first (`--check --diff`, rc=0) → apply (гость, inventory полигона): ok=15 changed=5 failed=0 skipped=2
- ssh/скрипты: `run.sh PILOT` (полигон), `kernel-build.sh` (НАСТОЯЩАЯ сборка в госте), QMP `system_reset` (ребут)

## Шаги

1. [pre] deps: gcc/make/flex/bison/bc/perl/sha256sum/dracut/install/stat + openssl-заголовки + `/usr/src/linux` — OK.
2. [1] роль kernel v2: `--check --diff` rc=0 → apply (ok=15 changed=5 failed=0; **включая новую задачу `udev | разворачиваем 70-btrfs-recheck.rules`** — фикс Wall-1, commit `797a09b`).
3. [2] sources (эмуляция emerge): kver определён (`6.18.68-gentoo`), `/usr/src/linux/.config` есть (конфиг bake) — OK.
4. [5] НАСТОЯЩАЯ сборка: `/usr/local/sbin/kernel-build.sh --tree /usr/src/linux --boot-dir /boot` — rc=0, buildstamp `2026_12_23-11_25_11` (инкрементально: make ~3 мин).
5. Гейты: initramfs новой сборки в /boot ✓; ESP-синк эмулирован (esp-sync.sh — копия на ESP1 + sha256) ✓.
6. [gate] sha256 дерево-копия == /boot == ESP1 == ESP2: `4d796b60c198ba3a460bb2d4d5996c8f9834a530c48ee56fd9968ddd19a43b0b` ✓.
7. grub cfg (main → новая сборка): grub-script-check ✓.
8. [6] ребут (QMP system_reset) → ssh ✓ → загружена новая main-запись (buildstamp в cmdline) ✓.
9. [7] пост-ребутный чек-лист — все пункты зелёные (ниже).
10. Результаты: `pilot-results.txt`; `report.json` status=pass (14:28:30).

## Гейты валидности (до перезагрузки)

| гейт | результат |
|---|---|
| сборка (make/modules_install) | pass (kernel-build.sh rc=0) |
| sha256 дерево == /boot == ESP | pass (`4d796b60…19a43b0b`; дерево-копия==/boot==ESP1==ESP2) |
| initramfs: собирается, ключевые модули, размер [1МБ, 512МБ] | pass (dracut шаг 3b; sanity-гейт внутри kernel-build.sh) |
| out-of-tree модули пересобраны под новое ядро | n/a (в госте out-of-tree модулей нет) |
| grub.cfg: grub-script-check | pass |

## Пост-ребутный чек-лист

- [x] `uname -r` == ожидаемое (`6.18.68-gentoo`)
- [x] sha256 работающего ядра == /boot == ESP (`4d796b60…`)
- [ ] microcode updated early — n/a (ВМ)
- [x] dmesg без новых error/fail (без panic/oops/BUG)
- [x] ключевые модули загружены — n/a (out-of-tree в госте нет; built-in политика — гейт роли)
- [x] btrfs device stats в порядке (все нулевые; missing 0)
- [x] сервисы хоста живы — sshd активен (ВМ: GPU/FLR n/a)
- [x] сеть и время — сеть жива (ip link UP); время: UTC в госте (ВМ)

## Откат

Не потребовался — прогон зелёный. План отката при провале: retention (N=2+safety) — загрузка с предыдущей main/safety-записи; ESP-fallback (сценарий T2); livecd + chroot-фикс (T8). Артефакты прогона — `.qemu/runs/PILOT/` (scenario.log, ansible-check/apply.log, kernel-build.log, serial.log, pilot-results.txt); очистка — `clean.sh PILOT`.

## Находки

**Wall-1 (гонка загрузки) — вскрыта пилотом, починена в рамках change:**

- Прогон №2 PILOT завис на ребуте: device-unit `dev-disk-by\x2duuid-<пул>.device` застрял в `inactive dead` при ВСЕХ дисках пула на месте (здоровый пул); symlink существует, ФС целая; загрузка висит вечно (`A start job is running for ...`, JobTimeoutSec=infinity, emergency-фолбэка нет).
- Root cause (diag5e–5l, уровень исходников): `64-btrfs.rules` (btrfs-progs) sticky-ит `SYSTEMD_READY=0` в udev db — чек `BTRFS_IOC_DEVICES_READY` (kernel `fs/btrfs/super.c`: скан устройства + `num_devices == total_devices`) на мультидисковом пуле гонится со сканом соседнего диска (~1 из ~12 ребутов; на degraded-пуле детерминированно — диска физически нет); правило флаг никогда не снимает (при выставленном флаге пропускает ре-чек), а systemd `src/core/device.c` (`DEVICE_BUSY_NOT_READY`) не plug'ит device-unit.
- Доказательства stuck-состояния: `SYSTEMD_READY=0` при `TAGS=:systemd:` в db застрявшего диска (diag5g H1); `udevadm trigger` и `daemon-reexec` не помогают (diag5f/5g/5h — флаг sticky, enumeration busy-устройства пропускает).
- Фикс: `roles/kernel/files/70-btrfs-recheck.rules` (commit `797a09b`) — на каждом событии btrfs-устройства ре-чек готовности + запись ТЕКУЩЕЙ истины (1/0), перекрыв sticky-0; ре-триггер из `64-btrfs.rules:15` даёт застрявшему диску ре-чек. Деплой — задачей роли (шаг [1] данного прогона).
- Верификация механизма (diag5l): правило доставляется dracut в initrd; на change-событиях пишет `SYSTEMD_READY=1` для здорового пула; штатная загрузка не сломана (boot → ssh → пул цел, devid 1+2).
- Честная оговорка: сама гонка на здоровом пуле детерминированно не воспроизведена (трюк `children_max=1` hang не дал — динамика гонки изучена не полностью); все звенья цепи подтверждены поотдельности (stuck-состояние → busy-логика → ре-триггер → ре-чек правилом → разблокировка).
- **Не починено (отдельная работа, решение оператора 2026-12-23):** degraded-кейс — чек честно вернёт 0 (диска нет) → hang остаётся. Предложенный оператором пакет (обсуждение 2026-12-23): degraded-запись GRUB (`rootflags=subvol=root,degraded` + cmdline-флаг) + override в правиле через `IMPORT{cmdline}` + `rd.timeout=<N>` на основных записях (hang → чистый emergency + rdsosreport). Записано в tasks.md Workflow follow-up.

## Вывод

Задача 8.1 — закрыта: end-to-end пайплайн скилла `kernel-update` на qemu-госте верифицирован (роль → sources → НАСТОЯЩАЯ сборка → гейты → ESP-синк → grub cfg → ребут в новую main-запись → пост-ребутный чек-лист), report.json и pilot-results.txt зелёные. Оговорки прогона: ESP-синк эмулирован (esp-sync.sh — роль grub2, не в госте); tuning [3]/[4] — конфиг bake + olddefconfig (гость не новый хост); чек-лист [7] адаптирован для ВМ (нет GPU/nvidia/microcode-early). Далее: 8.2 (финальная валидация), затем фаза 7 (ai — с разрешения оператора, check-first).

## Приложение: лог прогона

```text
run.sh: старт 2026-12-23T14:24:55+03:00 (topology=ai ssh_port=22001 ssh_ok=1)
[1] роль: ansible --check --diff rc=0 → apply ok=15 changed=5 failed=0 skipped=2
    (включая TASK [kernel : udev | разворачиваем 70-btrfs-recheck.rules (фикс Wall-1)])
[2] sources (эмуляция emerge): kver=6.18.68-gentoo; /usr/src/linux/.config есть
[5] kernel-build.sh rc=0; buildstamp=2026_12_23-11_25_11
[gate] initramfs-6.18.68-gentoo-2026_12_23-11_25_11.img в /boot
[gate] sha256 дерево-копия==/boot==ESP1==ESP2
       (4d796b60c198ba3a460bb2d4d5996c8f9834a530c48ee56fd9968ddd19a43b0b)
[PASS] grub-script-check нового cfg
[6] QMP system_reset → ssh после ребута; загружена новая main-запись
    (buildstamp=2026_12_23-11_25_11 в cmdline)
[7] uname -r == 6.18.68-gentoo; sha256 работающего == /boot == ESP;
    btrfs device stats нулевые; btrfs missing 0; sshd активен; сеть жива;
    dmesg без panic/oops/BUG
[step 14:28:30] СЦЕНАРИЙ ЗЕЛЁНЫЙ
run.sh: PILOT -> PASS (rc=0); откат: clean.sh PILOT
```