#!/bin/bash
# T3 — kernel panic при загрузке -> recordfail -> safety-запись (задача 5.5;
# spec tests/qemu-testbed: «паника -> recordfail -> safety», design D7).
#
# Механизм: каждая запись ставит recordfail=1+save_env перед загрузкой;
# при старте cfg флаг=1 => default=safety (индекс 2). Паника эмулируется
# panic=-1 в cmdline main-записи (ядро паникует сразу после mount root).
set -eu
# shellcheck source=/dev/null
source "$REPO_ROOT/tests/qemu/scripts/lib/scenario-lib.sh"

step "T3: старт"
setup_guest
check "ssh гостя доступен" guest_ssh true

# 1) main-запись: добавляем panic=-1 (загрузка обрывается паникой)
guest_ssh "set -e
mountpoint -q /efi || mount /efi
cp /efi/grub/grub.cfg /root/grub.cfg.bak
sed -i '0,/console=ttyS0/s|console=ttyS0|console=ttyS0 panic=-1|' /efi/grub/grub.cfg
grep -c 'panic=-1' /efi/grub/grub.cfg | grep -q '^1$'
sync"
check "main-запись с panic=-1" guest_ssh "grep -q 'panic=-1' /efi/grub/grub.cfg"

# 2) ребут: main паникует -> авто-перезапуск -> recordfail=1 => default=safety
step "T3: ребут (ожидаем panic -> recordfail -> safety)"
guest_reboot
check "ssh после recovery-загрузки" wait_ssh 420
check "паника видна в serial.log" serial_wait "Kernel panic" 60
CMDLINE="$(guest_ssh 'cat /proc/cmdline')"
case "$CMDLINE" in
    *qtst.entry=safety*) printf '[PASS] загружена safety-запись (recordfail сработал)\n' ;;
    *) printf '[FAIL] ожидается safety, получено: %s\n' "$CMDLINE"; FAILURES=$((FAILURES + 1)) ;;
esac
# 3) после успешной загрузки safety-сервис очистил recordfail
check "recordfail очищен после успешной загрузки" \
    guest_ssh "mountpoint -q /efi || mount /efi; ! grub-editenv /efi/grub/grubenv list | grep -q '^recordfail=1'"

finish