#!/bin/bash
# ROLE — прогон роли kernel v2 на запечённом госте (задача 5.6; spec
# tests/qemu-testbed «Прогон роли kernel на госте-полигоне»):
#   1. --check --diff через сгенерированный inventory (check-first);
#   2. apply;
#   3. верификация: скрипты роли на месте, expectation-файл отрендерен,
#      dracut-конфиг развёрнут, built-in чек-лист проходит на конфиге гостя.
# Деплой-плейбуки репозитория при этом не изменяются (spec).
set -eu
# shellcheck source=/dev/null
source "$REPO_ROOT/tests/qemu/scripts/lib/scenario-lib.sh"

step "ROLE: старт (гость $MODEL)"
check "ssh гостя доступен" guest_ssh true

PB="$REPO_ROOT/tests/qemu/playbooks/guest-kernel.yaml"
INV="$RUN_DIR/inventory.ini"
# плейбук лежит вне корня репозитория — пути ролей/модулей задаём явно
# (inventory репозитория и ansible.cfg не трогаем — spec: ansible-consumer)
export ANSIBLE_ROLES_PATH="$REPO_ROOT/roles"
[ -d "$REPO_ROOT/library" ] && export ANSIBLE_LIBRARY="$REPO_ROOT/library"
check "плейбук полигона существует" test -f "$PB"

step "ROLE: ansible --check --diff (check-first)"
rc=0
ansible-playbook -i "$INV" "$PB" --check --diff \
    >"$RUN_DIR/ansible-check.log" 2>&1 || rc=$?
check "ansible --check без ошибок (rc=$rc)" test "$rc" -eq 0
if grep -q "failed=0" "$RUN_DIR/ansible-check.log"; then
    printf '[PASS] play recap: failed=0\n'
else
    printf '[FAIL] play recap: failed!=0\n'
    FAILURES=$((FAILURES + 1))
fi

step "ROLE: apply"
rc=0
ansible-playbook -i "$INV" "$PB" >"$RUN_DIR/ansible-apply.log" 2>&1 || rc=$?
check "ansible apply без ошибок (rc=$rc)" test "$rc" -eq 0

step "ROLE: верификация артефактов роли на госте"
for f in kernel-bootstrap.sh kernel-build.sh kernel-retention.sh kernel-check-builtins.sh; do
    check "скрипт роли: /usr/local/sbin/$f" guest_ssh "test -x /usr/local/sbin/$f"
done
check "expectation-файл out-of-tree" \
    guest_ssh "grep -q 'expectation_version: 1' /usr/local/share/kernel-update/expected-modules.yaml"
check "dracut-конфиг роли" \
    guest_ssh "grep -q 'hostonly=' /etc/dracut.conf.d/99-home-it.conf"
check "built-in чек-лист проходит на конфиге гостя" \
    guest_ssh "/usr/local/sbin/kernel-check-builtins.sh --tree /usr/src/linux \
        --video none --critical 'BTRFS_FS SATA_AHCI VIRTIO_PCI VIRTIO_BLK VIRTIO_NET SERIAL_8250'"

step "ROLE: идемпотентность (второй apply — changed=0 или только manifest)"
rc=0
ansible-playbook -i "$INV" "$PB" >"$RUN_DIR/ansible-apply2.log" 2>&1 || rc=$?
check "второй apply без ошибок" test "$rc" -eq 0
if grep -q "changed=0" "$RUN_DIR/ansible-apply2.log"; then
    printf '[PASS] второй apply идемпотентен (changed=0)\n'
else
    printf '[WARN] второй apply не changed=0 — проверить ansible-apply2.log\n'
fi

finish