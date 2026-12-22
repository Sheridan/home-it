#!/bin/bash
# T2 — поломка main-записи -> fallback на ESP-копию (задача 5.5;
# spec tests/qemu-testbed: «main-запись не находит ядро -> fallback на ESP»).
#
# Механизм (design D1): grub.cfg с fallback=1 — при file not found на
# дефолтной записи GRUB переходит к следующей (esp-fb). Мутации — только
# overlay (ESP скопирована в overlay прогона).
set -eu
# shellcheck source=/dev/null
source "$REPO_ROOT/tests/qemu/scripts/lib/scenario-lib.sh"

step "T2: старт"
setup_guest
check "ssh гостя доступен" guest_ssh true

# 1) ломаем main-запись: путь к ядру -> заведомо отсутствующий
# (device-spec в cfg — ($root); \$ экранирован для host-оболочки guest_ssh)
guest_ssh "set -e
mountpoint -q /efi || mount /efi
cp /efi/grub/grub.cfg /root/grub.cfg.bak
sed -i '0,/linux (\$root)\/root\/boot\/vmlinuz/s|linux (\$root)/root/boot/vmlinuz|linux (\$root)/root/boot/MISSING-vmlinuz|' /efi/grub/grub.cfg
grep -q 'MISSING-vmlinuz' /efi/grub/grub.cfg
sync"
check "main-запись сломана (MISSING-vmlinuz)" guest_ssh "grep -q MISSING-vmlinuz /efi/grub/grub.cfg"

# 2) ребут: main падает (file not found) -> fallback=1 -> esp-fb грузится
step "T2: ребут (ожидаем fallback на ESP)"
guest_reboot
check "ssh после ребута (загрузка состоялась)" wait_ssh 300
CMDLINE="$(guest_ssh 'cat /proc/cmdline')"
case "$CMDLINE" in
    *qtst.entry=esp-fb*) printf '[PASS] загружена esp-fb-запись (fallback сработал)\n' ;;
    *) printf '[FAIL] ожидается esp-fb, получено: %s\n' "$CMDLINE"; FAILURES=$((FAILURES + 1)) ;;
esac
check "в serial.log виден grub (загрузчик работал)" serial_wait "GRUB|boot" 10

finish