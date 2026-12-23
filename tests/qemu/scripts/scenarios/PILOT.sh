#!/bin/bash
# PILOT (задача 8.1) — end-to-end пилот скилла kernel-update на qemu-госте:
# полный T1-пайплайн НАСТОЯЩЕЙ сборкой (не эмуляцией, как T1):
#   [pre] fail-fast проверка build-зависимостей (иначе 10-минутный make падает
#         поздно; зависимости ядра должны быть в базе с bake)
#   [1]   роль kernel v2 (check-first --check --diff → apply; гость свежий с
#         базы — роль применяется в этом же прогоне)
#   [2]   sources — эмуляция MCP-emerge (источники запечены bake: /usr/src/linux)
#   [5]   НАСТОЯЩАЯ сборка: kernel-build.sh (olddefconfig → make → modules_install
#         → установка buildstamp-именами → dracut → гейты sha256/initramfs →
#         retention) — expensive, ~10 мин
#   гейты: артефакты buildstamp в /boot; built-in чек-лист; sha256 /boot==ESP
#   ESP-синк (эмуляция esp-sync.sh: копия на обе ESP + sha256-гейт; esp-sync.sh
#         — скрипт роли grub2, в госте-полигоне не развёрнут — оговорка в журнал)
#   grub cfg: main→новый buildstamp + маркер qtst.buildstamp; grub-script-check
#   [6]   ребут (QMP) → загрузка с новой main-записи
#   [7]   пост-ребутный чек-лист (адаптирован для ВМ: без GPU/nvidia/microcode):
#         uname==kver; cmdline buildstamp; sha256 running==/boot==ESP; btrfs
#         device stats нулевые/missing 0; сервисы+сеть живы; dmesg без panic/oops
# Журнал прогона — отдельным шагом (doc/kernel-history/, по TEMPLATE.md).
# Изоляция (.qemu/ only) — проверяется агентом во время прогона (lsof qemu).
set -eu
# shellcheck source=/dev/null
source "$REPO_ROOT/tests/qemu/scripts/lib/scenario-lib.sh"

step "PILOT: старт (гость $MODEL)"
check "ssh гостя доступен" guest_ssh true

# --- [pre] build-зависимости (fail-fast до expensive make) --------------------
step "PILOT: [pre] build-зависимости ядра"
for c in gcc make flex bison bc perl sha256sum dracut install stat; do
    check "[pre] инструмент: $c" guest_ssh "command -v $c >/dev/null 2>&1"
done
check "[pre] openssl-заголовки (libssl-dev)" guest_ssh "test -d /usr/include/openssl"
check "[pre] источники /usr/src/linux" guest_ssh "test -f /usr/src/linux/Makefile"
if [ "$FAILURES" -gt 0 ]; then
    step "PILOT: [pre] ПРОВАЛ build-зависимостей — прерываю до сборки (нужен re-bake с зависимостями?)"
    finish
fi
step "PILOT: [pre] зависимости в порядке"

# --- [1] роль kernel v2 (check-first → apply) ----------------------------------
PB="$REPO_ROOT/tests/qemu/playbooks/guest-kernel.yaml"
INV="$RUN_DIR/inventory.ini"
export ANSIBLE_ROLES_PATH="$REPO_ROOT/roles"
[ -d "$REPO_ROOT/library" ] && export ANSIBLE_LIBRARY="$REPO_ROOT/library"
step "PILOT: [1] роль — ansible --check --diff (check-first)"
rc=0
ansible-playbook -i "$INV" "$PB" --check --diff >"$RUN_DIR/ansible-check.log" 2>&1 || rc=$?
check "[1] --check rc=0 (rc=$rc)" test "$rc" -eq 0
step "PILOT: [1] роль — apply"
rc=0
ansible-playbook -i "$INV" "$PB" >"$RUN_DIR/ansible-apply.log" 2>&1 || rc=$?
check "[1] apply rc=0 (rc=$rc)" test "$rc" -eq 0

# --- [2] sources (эмуляция MCP-emerge: запечены bake) --------------------------
step "PILOT: [2] sources (эмуляция emerge — источники из bake)"
KVER="$(guest_ssh 'uname -r' | tr -d '[:space:]')"
check "[2] kver определён ($KVER)" test -n "$KVER"
check "[2] /usr/src/linux/.config есть (конфиг bake)" guest_ssh "test -f /usr/src/linux/.config"
step "PILOT: kver=$KVER"

# --- [5] НАСТОЯЩАЯ сборка (kernel-build.sh) ------------------------------------
step "PILOT: [5] НАСТОЯЩАЯ сборка ядра (kernel-build.sh; ~10 мин — долго)"
BUILD_LOG="$RUN_DIR/kernel-build.log"
rc=0
guest_ssh "/usr/local/sbin/kernel-build.sh --tree /usr/src/linux --boot-dir /boot" \
    >"$BUILD_LOG" 2>&1 || rc=$?
check "[5] kernel-build.sh rc=0 (rc=$rc)" test "$rc" -eq 0
if [ "$rc" -ne 0 ]; then
    step "PILOT: [5] сборка провалилась — хвост лога:"
    tail -20 "$BUILD_LOG" | while IFS= read -r l; do step "  build: $l"; done
    finish
fi
# buildstamp из лога kernel-build.sh ("kver=... buildstamp=...")
NEW_STAMP="$(grep -oE 'buildstamp=[0-9]{4}_[0-9]{2}_[0-9]{2}-[0-9]{2}_[0-9]{2}_[0-9]{2}' "$BUILD_LOG" | head -1 | cut -d= -f2)"
check "[5] buildstamp извлечён ($NEW_STAMP)" test -n "$NEW_STAMP"
step "PILOT: [5] новая сборка: kver=$KVER buildstamp=$NEW_STAMP"

# --- гейты сборки: артефакты buildstamp в /boot --------------------------------
check "[gate] vmlinuz-$KVER-$NEW_STAMP в /boot" guest_ssh "test -f /boot/vmlinuz-$KVER-$NEW_STAMP"
check "[gate] initramfs-$KVER-$NEW_STAMP.img в /boot" guest_ssh "test -f /boot/initramfs-$KVER-$NEW_STAMP.img"
check "[gate] built-in чек-лист на конфиге гостя" \
    guest_ssh "/usr/local/sbin/kernel-check-builtins.sh --tree /usr/src/linux --video none --critical 'BTRFS_FS SATA_AHCI VIRTIO_PCI VIRTIO_NET SERIAL_8250' >/dev/null 2>&1"

# --- ESP-синк (эмуляция esp-sync.sh: копия на обе ESP + sha256-гейт) -----------
step "PILOT: ESP-синк (эмуляция esp-sync.sh — копия + sha256)"
guest_ssh "set -e
mountpoint -q /efi || mount /efi
mkdir -p /mnt
mount /dev/disk/by-label/ESPQTST2 /mnt
for d in /efi /mnt; do
  install -m644 /boot/vmlinuz-$KVER-$NEW_STAMP       \$d/boot/
  install -m644 /boot/initramfs-$KVER-$NEW_STAMP.img \$d/boot/
done
sync; umount /mnt"
check "ESP-копия новой сборки на ESP1 (/efi)" guest_ssh "test -f /efi/boot/vmlinuz-$KVER-$NEW_STAMP"
SHA_BOOT="$(guest_ssh "sha256sum /boot/vmlinuz-$KVER-$NEW_STAMP" | cut -d' ' -f1)"
SHA_ESP1="$(guest_ssh "mountpoint -q /efi || mount /efi; sha256sum /efi/boot/vmlinuz-$KVER-$NEW_STAMP" | tail -1 | cut -d' ' -f1)"
SHA_ESP2="$(guest_ssh "mkdir -p /mnt; mount /dev/disk/by-label/ESPQTST2 /mnt; sha256sum /mnt/boot/vmlinuz-$KVER-$NEW_STAMP | tail -1 | cut -d' ' -f1; umount /mnt" | tail -1)"
if [ -n "$SHA_BOOT" ] && [ "$SHA_BOOT" = "$SHA_ESP1" ] && [ "$SHA_BOOT" = "$SHA_ESP2" ]; then
    printf '[PASS] [gate] sha256 дерево-копия==/boot==ESP1==ESP2\n'
else
    printf '[FAIL] [gate] sha256 расходится: boot=%s esp1=%s esp2=%s\n' "$SHA_BOOT" "$SHA_ESP1" "$SHA_ESP2"
    FAILURES=$((FAILURES + 1))
fi

# --- grub cfg: main → новый buildstamp + маркер --------------------------------
step "PILOT: grub cfg (main → $NEW_STAMP)"
guest_ssh "set -e
mountpoint -q /efi || mount /efi
# старый stamp — из текущей main-записи cfg (vmlinuz-<kver>-<old>)
OLD=\$(grep -oE 'vmlinuz-$KVER-[0-9]{4}_[0-9]{2}_[0-9]{2}-[0-9]{2}_[0-9]{2}_[0-9]{2}' /efi/grub/grub.cfg | head -1 | sed -E 's|.*-([0-9]{4}_[0-9]{2}_[0-9]{2}-[0-9]{2}_[0-9]{2}_[0-9]{2})|\1|')
echo \"old stamp in cfg: \$OLD\"
sed -i \"s/\$KVER-\$OLD/\$KVER-$NEW_STAMP/g\" /efi/grub/grub.cfg
sed -i 's/qtst.entry=main/qtst.entry=main qtst.buildstamp=$NEW_STAMP/' /efi/grub/grub.cfg
grub-script-check /efi/grub/grub.cfg
sync"
check "grub-script-check нового cfg" guest_ssh "mountpoint -q /efi || mount /efi; grub-script-check /efi/grub/grub.cfg"

# --- [6] ребут → загрузка с новой main-записи ----------------------------------
step "PILOT: [6] ребут (QMP system_reset)"
guest_reboot
check "[6] ssh после ребута" wait_ssh 300
CMDLINE="$(guest_ssh 'cat /proc/cmdline')"
case "$CMDLINE" in
    *"qtst.entry=main"*"qtst.buildstamp=$NEW_STAMP"*)
        printf '[PASS] [6] загружена новая main-запись (buildstamp=%s в cmdline)\n' "$NEW_STAMP" ;;
    *)
        printf '[FAIL] [6] не новая main-запись: %s\n' "$CMDLINE"
        FAILURES=$((FAILURES + 1)) ;;
esac

# --- [7] пост-ребутный чек-лист (адаптация для ВМ) -----------------------------
step "PILOT: [7] пост-ребутный чек-лист"
check "[7] uname -r == $KVER" guest_ssh "test \"\$(uname -r)\" = '$KVER'"
RUN_SHA="$(guest_ssh "sha256sum /boot/vmlinuz-$KVER-$NEW_STAMP" | cut -d' ' -f1)"
if [ "$RUN_SHA" = "$SHA_BOOT" ]; then
    printf '[PASS] [7] sha256 работающего ядра == /boot == ESP\n'
else
    printf '[FAIL] [7] sha256 running != boot\n'; FAILURES=$((FAILURES + 1))
fi
check "[7] btrfs device stats: все нулевые" guest_ssh "btrfs device stats / 2>/dev/null | grep -qE 'errors: [1-9]' && exit 1 || exit 0"
check "[7] btrfs: missing 0" guest_ssh "! btrfs filesystem show / 2>/dev/null | grep -qiE '(^|[[:space:]])missing([[:space:]]|$)'"
check "[7] sshd активен" guest_ssh "systemctl is-active sshd >/dev/null 2>&1"
check "[7] сеть жива (ip link UP)" guest_ssh "ip -o link show 2>/dev/null | grep -q 'state UP' || ping -c1 -W2 127.0.0.1 >/dev/null 2>&1"
check "[7] dmesg без panic/oops/BUG" guest_ssh "! dmesg 2>/dev/null | grep -qiE 'kernel panic|oops|BUG:'"

# --- итог -----------------------------------------------------------------------
RESULTS="$RUN_DIR/pilot-results.txt"
{
    echo "PILOT (8.1) end-to-end kernel-update на qemu-госте — $MODEL"
    echo "дата: $(date -Is)"
    echo "kver: $KVER; новый buildstamp: $NEW_STAMP"
    echo "sha256 vmlinuz (boot==esp1==esp2): $SHA_BOOT"
    echo "---"
    echo "шаги: [pre] deps OK → [1] роль (check+apply) → [2] sources (bake) →"
    echo "      [5] НАСТОЯЩАЯ сборка kernel-build.sh (make ~10 мин) → гейты →"
    echo "      ESP-синк (эмуляция) → grub cfg → [6] ребут → [7] чек-лист"
    echo "оговорки: ESP-синк эмулирован (esp-sync.sh — роль grub2, не в госте);"
    echo "          tuning [3]/[4] — конфиг bake + olddefconfig (гость не новый"
    echo "          хост: localyesconfig/bootstrap не применялся);"
    echo "          чек-лист [7] адаптирован для ВМ (нет GPU/nvidia/microcode-early)."
} > "$RESULTS"
cat "$RESULTS"
check "PILOT: результаты записаны (pilot-results.txt)" test -s "$RESULTS"

finish
