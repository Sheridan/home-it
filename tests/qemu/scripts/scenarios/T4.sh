#!/bin/bash
# T4 — отвязка «флешки» через QMP на лету -> загрузка со второй (задача 5.5;
# spec tests/qemu-testbed: «одна флешка извлечена -> загрузка со второй»).
#
# Механизм: QMP device_del отвязывает SATA-контроллер QTST-FLASH-0 от
# работающего гостя; после перезагрузки прошивка находит загрузчик только
# на QTST-FLASH-1 (UEFI: removable-path BOOTX64.EFI второй ESP), система
# грузится с pool-raid1 (отказ одной флешки не критичен — design D1).
set -eu
# shellcheck source=/dev/null
source "$REPO_ROOT/tests/qemu/scripts/lib/scenario-lib.sh"

step "T4: старт"
setup_guest
check "ssh гостя доступен" guest_ssh true
check "обе флешки видны гостю до отвязки" \
    guest_ssh "ls /dev/disk/by-label/ | grep -q ESPQTST1 && ls /dev/disk/by-label/ | grep -q ESPQTST2"

# 1) hot-unplug QTST-FLASH-0 через QMP (id устройства задан vm_disk_args)
step "T4: QMP device_del QTST-FLASH-0"
qmp device_del '{"id": "hd-QTST-FLASH-0"}' >/dev/null
sleep 3
check "флешка 0 исчезла из гостя" \
    guest_ssh "! ls /dev/disk/by-label/ESPQTST1 >/dev/null 2>&1"
check "система жива после отвязки (root на пуле)" guest_ssh true

# 2) перезагрузка: загрузчик только на flash1
step "T4: ребут с одной флешкой"
guest_reboot
check "ssh после ребута" wait_ssh 300
CMDLINE="$(guest_ssh 'cat /proc/cmdline')"
case "$CMDLINE" in
    *qtst.entry=main*) printf '[PASS] загрузка с уцелевшей флешки (main)\n' ;;
    *) printf '[FAIL] не main-запись: %s\n' "$CMDLINE"; FAILURES=$((FAILURES + 1)) ;;
esac
check "флешка 1 цела (ESPQTST2 видна)" guest_ssh "ls /dev/disk/by-label/ESPQTST2"

finish