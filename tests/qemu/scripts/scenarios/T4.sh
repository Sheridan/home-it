#!/bin/bash
# T4 — одна «флешка» отсутствует -> загрузка со второй (задача 5.5;
# spec tests/qemu-testbed: «одна флешка извлечена -> загрузка со второй»).
#
# Механизм и отклонение от спека (урок матрицы 22.12 18:18): WHEN спека
# предполагает «QMP-отвязку на лету» — но шина SATA/IDE в qemu (ahci +
# ide-hd, продакшен-подобная топология полигона) hotplug НЕ поддерживает:
# device_del -> «Bus 'ahci-...' does not support hotplugging». Запечённое
# ядро (localyesconfig на SATA-железе) не содержит и virtio-blk/usb-storage
# драйверов — смена шины сломала бы загрузку запечённой системы. Поэтому
# «извлечение флешки» эмулируется ХОЛОДНО: ВМ стартует без QTST-FLASH-1
# (run.sh --omit-disk; передаёт matrix.sh). Семантическая цель спека
# сохранена полностью: загрузка с ESP уцелевшей флешки + факт загрузки в
# логе консоли. Omit'ается FLASH-1 (не FLASH-0): гость грузится с ESP1,
# /efi (LABEL=ESPQTST1) остаётся смонтируемым; отсутствие ESP2 не фатально
# (fstab: noauto+automount).
set -eu
# shellcheck source=/dev/null
source "$REPO_ROOT/tests/qemu/scripts/lib/scenario-lib.sh"

step "T4: старт (ВМ без QTST-FLASH-1)"
setup_guest
check "ssh гостя доступен" guest_ssh true
check "флешка 1 отсутствует у гостя (ESPQTST2 не видна)" \
    guest_ssh "! ls /dev/disk/by-label/ESPQTST2 >/dev/null 2>&1"
check "флешка 0 на месте (ESPQTST1 видна)" \
    guest_ssh "ls /dev/disk/by-label/ESPQTST1 >/dev/null"

CMDLINE="$(guest_ssh 'cat /proc/cmdline')"
case "$CMDLINE" in
    *qtst.entry=main*) printf '[PASS] загрузка с уцелевшей флешки (main)\n' ;;
    *) printf '[FAIL] не main-запись: %s\n' "$CMDLINE"; FAILURES=$((FAILURES + 1)) ;;
esac

# 2) перезагрузка: путь загрузки устойчив при одной флешке (recordfail после
# успешной загрузки чистит grub-recordfail-clear — он в базе с bake)
step "T4: ребут с одной флешкой"
guest_reboot
check "ssh после ребута" wait_ssh 300
CMDLINE="$(guest_ssh 'cat /proc/cmdline')"
case "$CMDLINE" in
    *qtst.entry=main*) printf '[PASS] ребут с одной флешкой — main\n' ;;
    *) printf '[FAIL] не main после ребута: %s\n' "$CMDLINE"; FAILURES=$((FAILURES + 1)) ;;
esac

finish
