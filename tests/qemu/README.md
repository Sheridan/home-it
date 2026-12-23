# tests/qemu — qemu-полигон для обкатки загрузки и обновления ядра

Изолированная виртуальная эмуляция топологий хостов (ai/spc/gate): прогон
изменений boot-схемы и kernel-rolей ДО раскатки на живые хосты. Канонический
контракт — spec `tests/qemu-testbed` (после archive —
`openspec/specs/tests/qemu-testbed/spec.md`); контекст — design D9 изменения
`kernel-update-automation`.

## Раскладка

```
tests/qemu/                  # git: скрипты, топологии, сценарии, guest-скрипты
  topologies/{ai,spc,gate}.yaml   # модель хоста: прошивка, пул, флешки, ресурсы
  scripts/
    lib/{guards,topo}.sh     # guard-проверки + чтение топологий
    fetch-livecd.sh          # ISO livecd по URL+sha из топологии -> .qemu/iso/
    bake.sh                  # установка системы с livecd -> запечённые базы + manifest
    run.sh <test-id>         # overlay из баз -> qemu -> сценарий -> report.json
    clean.sh <test-id>       # откат прогона (удаление overlay-артефактов)
    matrix.sh                # прогон матрицы T1-T6,T8 (UEFI-топология)
    scenario.sh              # общий каркас сценария (qmp/serial-хелперы)
  guest/                     # скрипты, запускаемые ВНУТРИ гостя
    bake-install.sh          # разметка/btrfs/stage3/chroot/ядро/grub (bake)
    scenario-*.sh            # сценарные шаги внутри гостя
.qemu/                       # вне git (runtime): iso/, bases/, runs/, logs
```

Правило изоляции: qemu работает ТОЛЬКО с файлами `.qemu/` (qcow2); сеть гостя —
user-mode (slirp) + hostfwd для ssh; единственная host-аппаратура — KVM
(разрешено оператором). Runtime-артефакты (образы, сокеты, логи, inventory,
отчёты) — в `.qemu/`, git их не видит.

## Топологии (модель → хост)

| модель | firmware | пул | «флешки» | ветка продакшена |
|---|---|---|---|---|
| ai    | OVMF (UEFI)   | 2×40G raid1 | 2×2G, QTST-FLASH-* | UEFI, btrfs RAID1 7-dev |
| spc   | OVMF (UEFI)   | 2×40G raid1 | 2×2G, QTST-FLASH-* | UEFI, mdraid1 2×SATA |
| gate  | SeaBIOS (BIOS)| 2×40G raid1 | 2×2G, QTST-FLASH-* | BIOS/MBR, 3×SATA, ext2 /boot |

Divergences от продакшена документируются в комментариях топологии (D9): размер
пула MAY быть меньше живого (семантика raid1 сохранена), «флешки» — SATA-эмуляция
с QTST-серийниками (USB-mass-storage qemu серийник не отдаёт, а guard-правило
by-id требует видимого серийника), console=ttyS0 в test-cmdline, нет GPU/nvidia-
ветки (проверяется конфигурационно), initramfs без nvidia/gpu-unlock firmware.

## Guards (второй замок против реального железа)

1. **Гостевые скрипты** (`source scripts/lib/guards.sh; require_qemu`) падают на
   реальном хосте с «Этот скрипт предназначен для запуска внутри qemu» (DMI
   sys_vendor=QEMU ИЛИ systemd-detect-virt != none).
2. **QTST-allowlist**: деструктивные операции гостевых скриптов — только на
   устройствах с серийниками `^QTST-` (вторая линия защиты, даже если скрипт
   запустили внутри чужой ВМ). Реальные серийники отвергаются.
3. **Хостовые скрипты** (`require_host`) падают при запуске внутри qemu-guest.
4. `/dev/sdX`-имена запрещены во всех скриптах полигона — только резолв по
   серийнику (`find_disk_by_serial`) или by-id (правило D8 продакшена).

**Отклонение (livecd-fallback, итерация 14:24):** на livecd-носителя bake
udev НЕ работает — `lsblk` не видит ATA-серийники (колонка SERIAL пуста),
и резолв по серийнику невозможен. Для этого случая `resolve_disks`
(bake-install.sh) имеет второй метод: ТОЧНЫЙ размер в байтах + транспорт +
строгая уникальность (ровно N дисков роли) + исключение съёмных (sr*/loop*)
и root-источника livecd. Метод применяется только внутри qemu-гостя
(require_qemu пройден) и только на bake-этапе; установленная система и
реальные хосты всегда идут по серийникам (метод 1 + QTST-allowlist).

## Жизненный цикл

```
scripts/fetch-livecd.sh <model>     # 1. ISO livecd + stage3 в .qemu/iso/ (sha256)
scripts/bake.sh <model>             # 2. установка Gentoo с livecd в ВМ:
                                    #    разметка → btrfs raid1 → stage3 → chroot →
                                    #    ядро (KVM-сборка) → dracut → grub на обе
                                    #    «флешки» → manifest.yaml → базы RO
scripts/run.sh T2                   # 3. overlay баз → qemu (serial+qmp+hostfwd) →
                                    #    inventory.ini → сценарий T2 → report.json
scripts/run.sh ROLE                 # 3'. прогон роли kernel на госте (5.6):
                                    #    check-first → apply → верификация
scripts/clean.sh T2                 # 4. откат: overlay удалены — система снова база
scripts/matrix.sh                   # 5. T1-T6,T8 подряд на UEFI-топологии
scripts/scenarios/T7.sh             #    (T7 — отдельный эксперимент, run.sh T7)
```

Каждый прогон получает собственный каталог `.qemu/runs/<id>/` (logs, overlays,
inventory, report.json); удаление прогона возвращает систему в запечённое
состояние (базы read-only, изменения — только в overlay).

## Ansible — consumer полигона

Роль kernel v2 проверяется на госте через inventory, генеримый прогоном
(`.qemu/runs/<id>/inventory.ini`, ssh через localhost:port-forward):

```
ansible-playbook <плейбук> -i .qemu/runs/T1/inventory.ini \
    --limit guest-ai -e kernel_testbed=true ...
```

inventory репозитория (`hosts`/`inventory/`) qemu-гостями НЕ пополняется;
деплой-плейбуки репозитория не знают о qemu.

## Матрица сценариев (spec tests/qemu-testbed)

| id | сценарий | что проверяется |
|---|---|---|
| T1 | штатное обновление | полный пайплайн: сборка → ESP-синк → cfg → ребут → валидность |
| T2 | поломка main-записи | fallback на esp-fb запись (цепочка D1) |
| T3 | kernel panic при загрузке | recordfail → safety-запись |
| T4 | отвязка флешки через QMP | загрузка со второй флешки |
| T5 | отвязка диска пула | raid1 degraded, загрузка работает |
| T6 | серия из 3 обновлений | retention N=2+safety, safety-копия валидна |
| T7 | GRUB↔btrfs-subvol | выбор схемы main-пути (задача 5.7, отдельный эксперимент) |
| T8 | ядро не грузится | livecd → serial-диагностика → chroot-фикс |

Зелёная соответствующая часть матрицы — предусловие миграции живого хоста
(фаза 7); UEFI-часть — для ai/spc, BIOS-часть (та же матрица на gate-топологии)
— для gate.

## Уроки прогона (2026-12-22, bake ai-20261222-155528 → T1)

1. **GRUB device-spec: переменная только в форме `($root)`.** Голый `(root)`
   GRUB 2.16 НЕ раскрывает как переменную — парсит как net-устройство без
   сервера (`error: no server is specified`, net.c) → запись молча падает,
   меню зацикливается, ядро не грузится (в serial.log ошибки перекрывает
   перерисовка меню — читать в терминале GRUB: сброс → «c» в окне отсчёта).
   Подтверждено empirically: `ls ($root)/root/boot/` видит ядро,
   `linux/initrd ($root)/...` + `boot` → ядро 6.18.68 грузится до systemd.
   Production-шаблону соответствует: заметка в roles/grub2/README (boot_prefix).
2. **fstab vfat без NLS-опций.** Ядро полигона = localyesconfig из livecd-
   конфига в chroot: NLS_ISO8859_1 в него не попал. Классическая handbook-
   строка `codepage=437,iocharset=iso8859-1,...,utf8` роняла /efi
   (`FAT-fs: IO charset iso8859-1 not found`) → local-fs.target →
   **emergency mode**; root без пароля (только ключ) → sulogin не пускает →
   ssh не поднимается → сценарий висит до таймаута. Диагноз: хвост
   serial.log (emergency-баннер), а не только report.json. Имена на ESP —
   ASCII, опции не нужны.
3. **livecd-консоль: keymap-промпт** (`dokeymap` в append) — команды,
   отправленные до его разрешения, съедаются как имя keymap; голый Enter =
   default (или промпт разрешается сам по таймауту). bake-drive/T8 это
   учитывают; новые serial-сценарии — тоже.
4. **QMP-hotplug на SATA/ahci не поддерживается** (qemu: «Bus 'ahci-...'
   does not support hotplugging») — T4/T5 эмулируют «извлечение» диска
   ХОЛОДНО: ВМ стартует без нужного диска (`run.sh --omit-disk`, передаёт
   matrix.sh). Отклонение от WHEN-формулировки спека («QMP-отвязка на лету»)
   задокументировано в шапках T4/T5; семантика (загрузка с уцелевшей
   флешки / degraded-raid1) сохранена. Альтернативы отклонены: virtio-blk —
   драйвера нет в запечённом ядре (localyesconfig на SATA-железе);
   pci-root-port+ACPI — тяжёлая перестройка топологии. T4 omit'ит FLASH-1
   (не FLASH-0) — /efi (ESP1) остаётся смонтируемым, отсутствие ESP2
   не фатально (noauto+automount).
5. **livecd с ISO грузится БЕЗ serial-консоли** (в ISO grub.cfg нет
   `console=ttyS0`) — T8 стартовал «в пустоту» 600s. run.sh `--cdrom`
   теперь дублирует bake-механизм: извлечение kernel/initrd/CDLABEL из ISO
   (xorriso) + `-kernel/-initrd/-append` с `console=tty0 console=ttyS0`.
6. **`-no-reboot` в qemu превращает reset в выход** (итерация 18:10):
   QMP `system_reset` принимается (`{}`), но qemu выходит вместо сброса —
   убран из `vm_qemu_base_args`; матрица целиком зависит от ребутов (T3 —
   вообще guest-reboot по `panic=1`).
7. **panic-инъекция для T3**: `panic=-1` панику НЕ вызывает (это таймаут
   после паники) и ломался sed'ом посередине `console=ttyS0,115200n8`.
   Верный механизм: `init=/bin/false` (PID 1 выходит → kernel panic
   «Attempted to kill init!») + `panic=1` (авторебут — GRUB видит
   recordfail и уходит на safety). Сервис grub-recordfail-clear (в базе с
   bake) чистит флаг только после УСПЕШНОЙ загрузки — загрузку, которая
   паникует, он не задевает.
8. **`.safety`-суффикс в retention**: файлы `<build>.safety` (конвенция
   bake — fallback-копия для записи 2 цепочки) маппятся теперь на СВОЮ
   сборку (суффикс срезается до разбора buildstamp) и сохраняются вместе
   с ней, а не удаляются как «legacy не-running» (урок матрицы 22.12 18:19).
9. **fw_cfg direct-boot (`-kernel/-initrd/-append`) переживает `system_reset`**
    (урок матрицы #3/#4 23.12 01:43/01:52): после rescue-фикса T8 QMP-reset
    перезагружал livecd-ядро заново (cmdline из `-append`), а с извлечённым CD
    initrd падал в debug-шелл — в починенную систему гость не грузился НИКОГДА.
    Eject-трей при этом заперт running-системой (root livecd — squashfs на CD):
    `eject` без `force=true` отвечает «locked and force was not specified».
    Патч ISO (xorriso `-update`) не спас: boot-каталог El Torito теряется
    («Discarded boot image»), OVMF оптический привод не грузит. Решение —
    ДВУХФАЗНЫЙ T8: фаза 1 (livecd через `-kernel`, фикс grub.cfg) →
    `vm_rescue_disk_reboot` гасит qemu и поднимает фазу 2 по `qemu-p2.args`
    (снапшот disk-boot-аргументов из run.sh, без cdrom/-kernel/-boot, свежие
    OVMF vars) — прошивка грузит ESP → починенную main-запись, как штатная
    загрузка T1–T6.

## Зависимости хоста

qemu (KVM), qemu-img, mkfs.fat/mke2fs, OVMF-прошивки (app-emulation/qemu
firmware-файлы), python3+pyyaml, openssh-client. Хост-разработка: spc.