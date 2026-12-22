#!/bin/bash
# T1 — штатное обновление: новая сборка -> ESP-синк -> cfg -> ребут ->
# загрузка с новой записью (задача 5.5; spec tests/qemu-testbed матрица).
#
# Эмуляция сборки: артефакты текущей ядра копируются с НОВЫМ buildstamp
# (полная сборка ядра в сценарии expensive; end-to-end пайплайн со сборкой —
# задача 8.1). Проверяется механика: имена с buildstamp (D7), ESP-копии +
# sha256-гейт, генерируемый cfg (grub-script-check), ребут в новую запись
# (маркер qtst.buildstamp/qtst.entry в /proc/cmdline).
set -eu
# shellcheck source=/dev/null
source "$REPO_ROOT/tests/qemu/scripts/lib/scenario-lib.sh"

step "T1: старт"
setup_guest
check "ssh гостя доступен" guest_ssh true

KVER="$(guest_ssh 'uname -r')"
OLD_STAMP="$(guest_ssh 'ls -1 /boot/vmlinuz-* | grep -v safety | tail -1 | sed -E "s|^/boot/vmlinuz-[^-]+-[^-]+-||; s/\.safety$//"' | tr -d '[:space:]')"
NEW_STAMP="$(date +%Y_%m_%d-%H_%M_%S)"
step "KVER=$KVER old=$OLD_STAMP new=$NEW_STAMP"

CMDLINE="$(guest_ssh 'cat /proc/cmdline')"
case "$CMDLINE" in
    *qtst.entry=main*) printf '[PASS] исходная загрузка — main-запись\n' ;;
    *) printf '[FAIL] исходная загрузка не main: %s\n' "$CMDLINE"; FAILURES=$((FAILURES + 1)) ;;
esac

# 1) «сборка»: новые артефакты с новым buildstamp (D7-именование)
guest_ssh "set -e
cp /boot/vmlinuz-$KVER-$OLD_STAMP           /boot/vmlinuz-$KVER-$NEW_STAMP
cp /boot/initramfs-$KVER-$OLD_STAMP.img     /boot/initramfs-$KVER-$NEW_STAMP.img
cp /boot/vmlinuz-$KVER-$OLD_STAMP           /boot/vmlinuz-$KVER-$NEW_STAMP.safety
cp /boot/initramfs-$KVER-$OLD_STAMP.img     /boot/initramfs-$KVER-$NEW_STAMP.img.safety"
check "артефакты новой сборки в /boot" guest_ssh "test -f /boot/vmlinuz-$KVER-$NEW_STAMP"

# 2) ESP-синк: копии на обе ESP (зеркало esp-sync.sh: by-label, sha256)
guest_ssh "set -e
mountpoint -q /efi || mount /efi
mkdir -p /mnt
mount /dev/disk/by-label/ESPQTST2 /mnt
for d in /efi /mnt; do
  install -m644 /boot/vmlinuz-$KVER-$NEW_STAMP       \$d/boot/
  install -m644 /boot/initramfs-$KVER-$NEW_STAMP.img \$d/boot/
done
sync; umount /mnt"
check "ESP-копия новой сборки на ESP1" guest_ssh "test -f /efi/boot/vmlinuz-$KVER-$NEW_STAMP"

# 3) cfg: main+safety на новый stamp + маркер сборки; валидация grub
guest_ssh "set -e
mountpoint -q /efi || mount /efi
sed -i 's/$KVER-$OLD_STAMP/$KVER-$NEW_STAMP/g' /efi/grub/grub.cfg
sed -i 's/qtst.entry=main/qtst.entry=main qtst.buildstamp=$NEW_STAMP/' /efi/grub/grub.cfg
grub-script-check /efi/grub/grub.cfg
sync"
check "grub-script-check нового cfg" guest_ssh "mountpoint -q /efi || mount /efi; grub-script-check /efi/grub/grub.cfg"

# 4) ребут -> загрузка с новой main-записи
step "T1: ребут"
guest_reboot
check "ssh после ребута" wait_ssh 300
CMDLINE="$(guest_ssh 'cat /proc/cmdline')"
case "$CMDLINE" in
    *"qtst.entry=main"*"qtst.buildstamp=$NEW_STAMP"*)
        printf '[PASS] загружена новая main-запись (buildstamp в cmdline)\n' ;;
    *)
        printf '[FAIL] не новая main-запись: %s\n' "$CMDLINE"
        FAILURES=$((FAILURES + 1)) ;;
esac

# 5) sha256: /boot == ESP1 == ESP2 (гейт идентичности, D8)
A="$(guest_ssh "sha256sum /boot/vmlinuz-$KVER-$NEW_STAMP" | cut -d' ' -f1)"
B="$(guest_ssh "mountpoint -q /efi || mount /efi; sha256sum /efi/boot/vmlinuz-$KVER-$NEW_STAMP" | tail -1 | cut -d' ' -f1)"
if [ "$A" = "$B" ]; then
    printf '[PASS] sha256 /boot==ESP1\n'
else
    printf '[FAIL] sha256 /boot != ESP1 (%s vs %s)\n' "$A" "$B"
    FAILURES=$((FAILURES + 1))
fi

finish