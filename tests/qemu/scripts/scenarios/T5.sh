#!/bin/bash
# T5 — диск пула отсутствует -> raid1 degraded грузит (задача 5.5;
# spec tests/qemu-testbed: «degraded-пул -> raid1 грузит»).
#
# Механизм и отклонение от спека: как в T4 — QMP-hotplug на SATA/ahci не
# поддерживается моделью шины qemu (device_del -> «Bus ... does not support
# hotplugging», урок матрицы 22.12 18:18); запечённое ядро без virtio-blk.
# «Отвязка диска пула» эмулируется ХОЛОДНО: ВМ стартует без QTST-POOL-1
# (run.sh --omit-disk; передаёт matrix.sh). btrfs raid1 (метаданные+данные
# в зеркале) работает на оставшемся устройстве; семантика спека сохранена.
set -eu
# shellcheck source=/dev/null
source "$REPO_ROOT/tests/qemu/scripts/lib/scenario-lib.sh"

step "T5: старт (ВМ без QTST-POOL-1)"
setup_guest
check "ssh гостя доступен" guest_ssh true
check "пул после отсутствия: 1 QTST-POOL диск" \
    guest_ssh "lsblk -rno NAME,SERIAL | grep -c QTST-POOL | grep -q '^1$'"
check "btrfs degraded, ФС доступна на запись" \
    guest_ssh "touch /root/t5-write && rm /root/t5-write"

# 2) перезагрузка с одним устройством пула: путь загрузки устойчив
step "T5: ребут с degraded-пулом"
guest_reboot
check "ssh после ребута" wait_ssh 300
check "raid1 смонтирован с 1 устройством пула" \
    guest_ssh "lsblk -rno NAME,SERIAL | grep -c QTST-POOL | grep -q '^1$'"
check "запись на ФС доступна" guest_ssh "echo t5 > /root/t5 && grep -q t5 /root/t5"
CMDLINE="$(guest_ssh 'cat /proc/cmdline')"
case "$CMDLINE" in
    *qtst.entry=main*) printf '[PASS] загрузка с degraded-пулом (main)\n' ;;
    *) printf '[FAIL] не main-запись: %s\n' "$CMDLINE"; FAILURES=$((FAILURES + 1)) ;;
esac

finish
