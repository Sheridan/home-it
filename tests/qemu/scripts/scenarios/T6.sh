#!/bin/bash
# T6 — серия из 3 обновлений -> retention+safety валидна (задача 5.5;
# spec tests/qemu-testbed: «серия обновлений -> retention/safety»;
# spec system/boot-layout «Retention ядер и initramfs»).
#
# Механизм: 3 цикла «сборка» (эмуляция: копия артефактов с новым
# buildstamp) -> ESP-синк каждого цикла -> прогон НАСТОЯЩЕГО
# kernel-retention.sh роли (доставлен из repo в гостя) N=2 -> проверка
# политики (top-2 + safety + текущее) -> ребут в свежей записи.
set -eu
# shellcheck source=/dev/null
source "$REPO_ROOT/tests/qemu/scripts/lib/scenario-lib.sh"

step "T6: старт"
setup_guest
check "ssh гостя доступен" guest_ssh true

KVER="$(guest_ssh 'uname -r')"
RETENTION="$REPO_ROOT/roles/kernel/files/kernel-retention.sh"
[ -f "$RETENTION" ] || { printf '[FAIL] нет %s\n' "$RETENTION"; exit 1; }
scp -i "$SSH_KEY" -P "$SSH_PORT" -o StrictHostKeyChecking=no \
    -o UserKnownHostsFile=/dev/null "$RETENTION" root@127.0.0.1:/usr/local/sbin/kernel-retention.sh >/dev/null

BASE_STAMP="$(guest_ssh 'ls -1 /boot/vmlinuz-* | grep -v safety | tail -1 | sed -E "s|^/boot/vmlinuz-[^-]+-[^-]+-||"' | tr -d '[:space:]')"
STAMPS=()
for i in 1 2 3; do
    # stamp СТРОГО YYYY_MM_DD-HH_MM_SS (STAMP_RE kernel-retention.sh; суффикс
    # -cN делал имена неклассифицируемыми для retention). Уникальность циклов —
    # sleep 1 ниже (разные секунды).
    STAMP="$(date +%Y_%m_%d-%H_%M_%S)"
    STAMPS+=("$STAMP")
    step "T6: цикл обновления $i (stamp=$STAMP)"
    guest_ssh "set -e
cp /boot/vmlinuz-$KVER-$BASE_STAMP       /boot/vmlinuz-$KVER-$STAMP
cp /boot/initramfs-$KVER-$BASE_STAMP.img /boot/initramfs-$KVER-$STAMP.img
cp /boot/vmlinuz-$KVER-$STAMP            /boot/vmlinuz-$KVER-$STAMP.safety
cp /boot/initramfs-$KVER-$STAMP.img      /boot/initramfs-$KVER-$STAMP.img.safety
mountpoint -q /efi || mount /efi
install -m644 /boot/vmlinuz-$KVER-$STAMP       /efi/boot/
install -m644 /boot/initramfs-$KVER-$STAMP.img /efi/boot/
# sed -E: паттерн [0-9][0-9_]*-[0-9][0-9_:]* матчит ВЕСЬ buildstamp
# (YYYY_MM_DD-HH_MM_SS — STAMP_RE retention); grep-гейт: новый stamp в cfg
sed -i -E 's|vmlinuz-$KVER-[0-9][0-9_]*-[0-9][0-9_:]*|vmlinuz-$KVER-$STAMP|g; s|initramfs-$KVER-[0-9][0-9_]*-[0-9][0-9_:]*|initramfs-$KVER-$STAMP|g' /efi/grub/grub.cfg
grep -q 'vmlinuz-$KVER-$STAMP' /efi/grub/grub.cfg
sync"
    sleep 1 # buildstamp-имена различимы; порядок сортировки каталога
done

# retention: политика N=2 + safety; защита текущей сборки
# (полный путь: retention проверяет -e "$p" от CWD ssh-сессии)
check "kernel-retention.sh: прогон (keep=2, protect=latest)" \
    guest_ssh "chmod +x /usr/local/sbin/kernel-retention.sh
/usr/local/sbin/kernel-retention.sh --boot-dir /boot --keep 2 --protect /boot/vmlinuz-$KVER-${STAMPS[2]} || exit 1"

# проверка политики: осталось 2 свежих buildstamp + safety; кладбища нет
LATEST="${STAMPS[2]}"; PREW="${STAMPS[1]}"; OLD1="${STAMPS[0]}"
check "retention: свежая сборка на месте" guest_ssh "test -f /boot/vmlinuz-$KVER-$LATEST"
check "retention: вторая по свежести на месте" guest_ssh "test -f /boot/vmlinuz-$KVER-$PREW"
check "retention: стартовая сборка удалена" guest_ssh "! test -f /boot/vmlinuz-$KVER-$OLD1"
check "retention: safety-копия на месте" guest_ssh "ls /boot/vmlinuz-*safety* | grep -q ."
check "retention: .bak/-кладбища нет" guest_ssh "! ls /boot/ | grep -qE '\\.bak|\\.old'"

# ребут в свежей записи
step "T6: ребут после серии обновлений"
guest_reboot
check "ssh после ребута" wait_ssh 300
CMDLINE="$(guest_ssh 'cat /proc/cmdline')"
case "$CMDLINE" in
    *qtst.entry=main*) printf '[PASS] загрузка main после серии обновлений\n' ;;
    *) printf '[FAIL] не main: %s\n' "$CMDLINE"; FAILURES=$((FAILURES + 1)) ;;
esac

finish