#!/bin/bash
# T5 — отвязка диска пула -> raid1 degraded грузит (задача 5.5;
# spec tests/qemu-testbed: «degraded-пул -> raid1 грузит»).
#
# Механизм: QMP device_del отвязывает SATA-диск QTST-POOL-1 (id=hd-QTST-POOL-1,
# см. vm_disk_args; пул — SATA, урок итерации 13:23); btrfs
# raid1 продолжает работать (degraded), перезагрузка с одного устройства
# пула успешна (metadata raid1: вторая копия на месте).
set -eu
# shellcheck source=/dev/null
source "$REPO_ROOT/tests/qemu/scripts/lib/scenario-lib.sh"

step "T5: старт"
setup_guest
check "ssh гостя доступен" guest_ssh true
check "пул до отвязки: 2 QTST-POOL диска" \
    guest_ssh "lsblk -rno NAME,SERIAL | grep -c QTST-POOL | grep -q '^2$'"

# 1) hot-unplug QTST-POOL-1
step "T5: QMP device_del QTST-POOL-1"
qmp device_del '{"id": "hd-QTST-POOL-1"}' >/dev/null
sleep 3
check "диск пула 1 исчез из гостя" \
    guest_ssh "lsblk -rno NAME,SERIAL | grep -c QTST-POOL | grep -q '^1$'"
check "btrfs degraded, ФС доступна на запись" \
    guest_ssh "touch /root/t5-write && rm /root/t5-write"

# 2) перезагрузка с одним устройством пула
step "T5: ребут с degraded-пулом"
guest_reboot
check "ssh после ребута" wait_ssh 300
check "raid1 смонтирован с 1 устройством пула" \
    guest_ssh "lsblk -rno NAME,SERIAL | grep -c QTST-POOL | grep -q '^1$'"
check "запись на ФС доступна" guest_ssh "echo t5 > /root/t5 && grep -q t5 /root/t5"

finish