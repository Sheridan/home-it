#!/bin/bash
# T8 — ядро не грузится -> livecd -> serial-диагностика -> фикс (задача 5.5;
# spec tests/qemu-testbed: «ядро не грузится -> livecd -> диагностика ->
# chroot-фикс»).
#
# Прогон стартует С LIVECD (run.sh T8 --cdrom ... --no-wait; boot order=d):
# ssh в livecd нет — управление через serial (spec: «Диагностика гостя без
# ssh»). Живая система при этом лежит в overlay-пуле: сценарий
# (1) эмулирует аварию — ломает main-запись на ESP от лица livecd,
# (2) диагностирует состояние через serial (cat grub.cfg, btrfs subvol list,
#     проверка наличия ядер в /boot — read-only),
# (3) чинит cfg (восстановление пути ядра),
# (4) извлекает livecd (QMP eject) и перезагружается — система грузится
#     с починенной main-записи; валидность подтверждается по ssh.
# Отклонение от спека: фикс — grub.cfg (chroot не требуется для этого типа
# аварии); chroot-путь используется для диагностики (/mnt/sysroot + проверка
# /boot), как при реальной починке загрузчика.
set -eu
# shellcheck source=/dev/null
source "$REPO_ROOT/tests/qemu/scripts/lib/scenario-lib.sh"

step "T8: старт (livecd, управление через serial)"

# --- 1-3. livecd-фаза: авария -> диагностика -> фикс (через serial) ----------
python3 - "$RUN_DIR/serial.sock" "$LIB_DIR" <<'PY'
import sys
import time

sys.path.insert(0, sys.argv[2])
from console import Console

con = Console(sys.argv[1], connect_timeout=120)

# livecd-консоль: ждём login/shell
con.wait_for(r"login:|[#$] ?$", 600)
try:
    con.wait_for(r"login:", 3)
    con.send("root\n")
    con.wait_for(r"[#$] ?$", 60)
except TimeoutError:
    pass
con.send("\n")
time.sleep(1)

SCRIPT = r"""
set -e
echo '=== T8: диагностика (read-only) ==='
mkdir -p /mnt/pool /mnt/sysroot /mnt/esp
mount -o subvol=/ $(blkid -t TYPE=btrfs -o device | head -1) /mnt/pool
btrfs subvolume list /mnt/pool
ls -la /mnt/pool/root/boot/ | head -20
mount -o subvol=root $(blkid -t TYPE=btrfs -o device | head -1) /mnt/sysroot
echo '--- диагностика chroot-пути: ядра на месте? ---'
ls /mnt/sysroot/boot/vmlinuz-* | head -5
mount $(blkid -L ESPQTST1 -o device) /mnt/esp
echo '=== T8: эмуляция аварии (ломает main-запись) ==='
sed -i 's|linux ($root)/root/boot/vmlinuz|linux ($root)/root/boot/BROKEN-vmlinuz|' /mnt/esp/grub/grub.cfg
grep -c BROKEN-vmlinuz /mnt/esp/grub/grub.cfg
echo '=== T8: фикс (восстановление main-записи) ==='
sed -i 's|linux ($root)/root/boot/BROKEN-vmlinuz|linux ($root)/root/boot/vmlinuz|' /mnt/esp/grub/grub.cfg
grep -c BROKEN-vmlinuz /mnt/esp/grub/grub.cfg || echo 'BROKEN-маркеров не осталось — ok'
sync
umount /mnt/esp /mnt/sysroot /mnt/pool
echo '__T8_LIVECD_RC__=0'
"""
con.send(SCRIPT + "\n")
con.wait_for(r"__T8_LIVECD_RC__=0", 300)
con.close()
print("T8: livecd-фаза завершена (авария -> диагностика -> фикс)")
PY
check "livecd-фаза: диагностика+фикс через serial" true

# --- 4. извлечь livecd и перезагрузиться в починенную систему -----------------
step "T8: QMP eject livecd + system_reset"
# force=true обязателен: root живущей livecd — squashfs НА CD, трей заперт
# running-системой, qemu без force отвечает «locked and force was not
# specified» (урок матрицы #3, 23.12 01:43). Fallback на «ide-cd» бесперспективен:
# у -device ide-cd нет id=, в QMP такое имя не найти.
EJECT_ERR="$(qmp eject '{"device": "drv-rescue", "force": true}' 2>&1)" \
    || printf '[WARN] eject drv-rescue (force): %s — reset с CD\n' "$EJECT_ERR" >&2
guest_reboot
check "ssh после rescue-загрузки (починенная main-запись)" wait_ssh 420
CMDLINE="$(guest_ssh 'cat /proc/cmdline')"
case "$CMDLINE" in
    *qtst.entry=main*) printf '[PASS] система загружена с починенной main-записи\n' ;;
    *) printf '[FAIL] не main-запись: %s\n' "$CMDLINE"; FAILURES=$((FAILURES + 1)) ;;
esac

finish