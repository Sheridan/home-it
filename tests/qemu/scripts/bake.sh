#!/bin/bash
# bake.sh — запекание базового образа топологии: установка Gentoo с livecd
# в ВМ -> ядро -> dracut -> grub на обе «флешки» -> manifest -> базы RO
# (openspec change kernel-update-automation, задача 5.3; spec
# tests/qemu-testbed «Bake базовых образов с livecd и manifest»).
#
# Использование: tests/qemu/scripts/bake.sh <model> [--force]
#   <model>  ai|spc|gate (топология tests/qemu/topologies/<model>.yaml)
#   --force  перепечь (существующие базы удаляются)
#
# Артефакты: .qemu/bases/<model>/ (базы RO + manifest.yaml),
#            .qemu/bakes/<model>-<timestamp>/ (лог прогона, tools.iso).
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/../../.." && pwd)"
# shellcheck source=/dev/null
source "$SCRIPT_DIR/lib/guards.sh"
# shellcheck source=/dev/null
source "$SCRIPT_DIR/lib/topo.sh"
# shellcheck source=/dev/null
source "$SCRIPT_DIR/lib/vm.sh"

require_host  # bake создаёт образы и запускает qemu — только на хосте

model="${1:-}"; shift || true
force=0
[ "${1:-}" = "--force" ] && force=1
if [ -z "$model" ]; then
    printf 'использование: %s <model> [--force]\n' "$(basename -- "$0")" >&2
    exit 2
fi
eval "$(topo_eval "$model")"

BASES="$REPO_ROOT/.qemu/bases/$model"
STAMP="$(date +%Y%m%d-%H%M%S)"
BAKES="$REPO_ROOT/.qemu/bakes/${model}-${STAMP}"
mkdir -p "$BAKES"
logf="$BAKES/bake.log"
exec > >(tee -a "$logf") 2>&1

say() { printf '[bake.sh %s] %s\n' "$(date +%H:%M:%S)" "$*"; }
die() { printf '[bake.sh] ОШИБКА: %s\n' "$*" >&2; exit 1; }

if [ -d "$BASES" ]; then
    [ "$force" -eq 1 ] || die "базы уже существуют: $BASES (или --force)"
    say "--force: удаляю существующие базы"
    # базы после bake read-only ВМЕСТЕ с каталогом (chmod -R a-w) — rm внутри
    # каталога без write-бита падает «Отказано в доступе» (итерация 16:49)
    chmod -R u+w -- "$BASES" 2>/dev/null || true
    rm -rf -- "$BASES"
fi
mkdir -p "$BASES"

for c in qemu-system-x86_64 qemu-img xorriso parted curl; do
    command -v "$c" >/dev/null 2>&1 || die "нет команды: $c"
done

# --- 1. livecd + stage3 (fetch-livecd идемпотентен) --------------------------
say "fetch-livecd $model"
"$SCRIPT_DIR/fetch-livecd.sh" "$model" || die "fetch-livecd провалился"

ISO_NAME="$(basename -- "$QTO_LIVECD_URL")"
ISO="$REPO_ROOT/.qemu/iso/$ISO_NAME"
STAGE3_NAME="$(basename -- "$QTO_STAGE3_URL")"
STAGE3="$REPO_ROOT/.qemu/iso/$STAGE3_NAME"

# --- 2. извлечение ядра/initrd/config/grub.cfg из ISO ------------------------
# Автоматизация загрузки: -kernel/-initrd/-append (ISO- grub.cfg показывает
# штатные параметры live-загрузки; CDLABEL парсим из него же).
say "извлечение kernel/initrd/config из ISO"
mkdir -p "$BAKES/iso-boot"
xorriso -indev "$ISO" -osirrox on \
    -extract /boot/gentoo      "$BAKES/iso-boot/vmlinuz" \
    -extract /boot/gentoo.igz  "$BAKES/iso-boot/initrd.img" \
    -extract /boot/gentoo-config "$BAKES/iso-boot/livecd.config" \
    -extract /boot/grub/grub.cfg "$BAKES/iso-boot/iso-grub.cfg" \
    >/dev/null || die "не удалось извлечь загрузочные файлы из ISO"
CDLABEL="$(sed -n 's/.*CDLABEL=\([^ ]*\).*/\1/p' "$BAKES/iso-boot/iso-grub.cfg" | head -1)"
[ -n "$CDLABEL" ] || die "не найден CDLABEL в ISO grub.cfg"
say "CDLABEL=$CDLABEL"

# --- 3. tools-ISO: guest-скрипты + stage3 + ключ + bootstrap ------------------
say "сборка tools-ISO"
TOOLS_STAGE="$BAKES/tools-stage"
mkdir -p "$TOOLS_STAGE/guest"
cp "$REPO_ROOT/tests/qemu/guest/bake-install.sh" "$TOOLS_STAGE/guest/"
cp "$SCRIPT_DIR/lib/guards.sh"                   "$TOOLS_STAGE/guest/guards.sh"
cp "$REPO_ROOT/roles/kernel/files/kernel-bootstrap.sh" "$TOOLS_STAGE/kernel-bootstrap.sh"
cp "$BAKES/iso-boot/livecd.config"               "$TOOLS_STAGE/livecd.config"
cp -l -- "$STAGE3" "$TOOLS_STAGE/$STAGE3_NAME" 2>/dev/null || cp -- "$STAGE3" "$TOOLS_STAGE/"
SSH_KEY=""
for k in "$HOME/.ssh/id_ed25519.pub" "$HOME/.ssh/id_rsa.pub"; do
    [ -r "$k" ] && SSH_KEY="$k" && break
done
[ -n "$SSH_KEY" ] || die "нет ssh-публичного ключа (~/.ssh/id_*.pub) для гостя"
cp -- "$SSH_KEY" "$TOOLS_STAGE/ssh_key.pub"
TOOLS_ISO="$BAKES/tools.iso"
xorriso -as mkisofs -V TOOLS -iso-level 3 -o "$TOOLS_ISO" "$TOOLS_STAGE" >/dev/null \
    || die "сборка tools-ISO провалилась"

# --- 4. диски баз (sparse qcow2; серийники QTST-* — guards/guest-резолв) -----
say "создание дисков баз"
POOL_SERIALS=""
i=0
while [ "$i" -lt "$QTO_POOL_DISKS" ]; do
    f="$BASES/pool-$i.qcow2"
    qemu-img create -f qcow2 "$f" "$QTO_POOL_DISK_SIZE" >/dev/null
    POOL_SERIALS="$POOL_SERIALS QTST-POOL-$i"
    i=$((i + 1))
done
FLASH_SERIALS=""
i=0
while [ "$i" -lt "$QTO_FLASH_COUNT" ]; do
    f="$BASES/flash-$i.qcow2"
    qemu-img create -f qcow2 "$f" "$QTO_FLASH_SIZE" >/dev/null
    FLASH_SERIALS="$FLASH_SERIALS QTST-FLASH-$i"
    i=$((i + 1))
done
say "пул:${POOL_SERIALS# } флешки:${FLASH_SERIALS# }"

# точные байтовые размеры (fallback-резолв гостя: livecd без udev серийников
# не видит — см. resolve_disks в bake-install.sh)
virtual_bytes() {
    qemu-img info -- "$1" | sed -n 's/.*virtual size:.*(\([0-9]\+\) bytes).*/\1/p'
}
POOL_BYTES="$(virtual_bytes "$BASES/pool-0.qcow2")"
FLASH_BYTES="$(virtual_bytes "$BASES/flash-0.qcow2")"
[ -n "$POOL_BYTES" ] && [ -n "$FLASH_BYTES" ] || die "не удалось определить байтовые размеры дисков"
say "размеры: пул=${POOL_BYTES}B флешка=${FLASH_BYTES}B"

# --- 5. запуск qemu: livecd (kernel+initrd из ISO) + tools-ISO ----------------
QEMU_ARGS=()
vm_qemu_base_args "$model" "$BAKES" QEMU_ARGS
vm_firmware_args "$model" "$BAKES" QEMU_ARGS || die "прошивка"
i=0
while [ "$i" -lt "$QTO_POOL_DISKS" ]; do
    # пул — SATA (ata-серийник виден гостю всегда; ближе к продакшену, чем
    # virtio — урок итерации 13:23 с virtio-резолвом)
    vm_disk_args "$BASES/pool-$i.qcow2" "QTST-POOL-$i" sata "" QEMU_ARGS
    i=$((i + 1))
done
i=0
while [ "$i" -lt "$QTO_FLASH_COUNT" ]; do
    vm_disk_args "$BASES/flash-$i.qcow2" "QTST-FLASH-$i" sata "" QEMU_ARGS
    i=$((i + 1))
done
QEMU_ARGS+=(
    -boot "order=d"
    -kernel "$BAKES/iso-boot/vmlinuz"
    -initrd "$BAKES/iso-boot/initrd.img"
    -append "dokeymap nodhcp root=live:CDLABEL=$CDLABEL rd.live.dir=/ rd.live.squashimg=image.squashfs cdroot console=tty0 console=ttyS0,115200n8"
)
vm_cdrom_args "$ISO" QEMU_ARGS livecd
vm_cdrom_args "$TOOLS_ISO" QEMU_ARGS tools
say "запуск qemu (bake)"
"${QEMU_ARGS[@]}" || die "qemu не стартовал (см. $logf)"

cleanup_qemu() {
    if [ -f "$BAKES/qemu.pid" ] && kill -0 "$(cat "$BAKES/qemu.pid")" 2>/dev/null; then
        kill "$(cat "$BAKES/qemu.pid")" 2>/dev/null || true
    fi
}
trap cleanup_qemu EXIT

# --- 6. serial-драйвер: логин + запуск guest-скрипта + manifest ---------------
GUEST_CMD="mkdir -p /mnt/tools && mount -o ro \"\$(blkid -t LABEL=TOOLS -o device | head -1)\" /mnt/tools && bash /mnt/tools/guest/bake-install.sh --model $model --pool-serials \"${POOL_SERIALS# }\" --flash-serials \"${FLASH_SERIALS# }\" --pool-bytes $POOL_BYTES --flash-bytes $FLASH_BYTES --pool-count $QTO_POOL_DISKS --flash-count $QTO_FLASH_COUNT --tools-dir /mnt/tools --stage3 /mnt/tools/$STAGE3_NAME --firmware ${QTO_FIRMWARE:-ovmf} >/dev/console 2>&1"

say "serial-драйвер (ожидание shell гостя; bake может идти десятки минут)"
python3 "$SCRIPT_DIR/bake-drive.py" \
    --serial-sock "$BAKES/serial.sock" \
    --qmp "$BAKES/qmp.sock" \
    --command "$GUEST_CMD" \
    --manifest-out "$BASES/manifest.yaml" \
    --log "$logf" || die "bake-drive провалился (см. $logf и $BAKES/serial.log)"

# --- 6b. ждём реального выхода qemu до sha-сверки ----------------------------
# Финальный flush qcow2 происходит при ЗАКРЫТИИ образа процессом qemu;
# system_powerdown асинхронен — без ожидания sha256sum в шаге 7 гонится с
# flush'ем (урок 2026-12-23: stale sha256 flash-дисков в manifest — flash
# пишутся в госте последними, их qcow2-метаданные были dirty на момент
# хеша; pool-дискам не попало). Ждём смерть pid'а (до 60s), потом 1s на
# добивание flush'ов ФС.
if [ -f "$BAKES/qemu.pid" ]; then
    qpid="$(cat "$BAKES/qemu.pid" 2>/dev/null || true)"
    if [ -n "$qpid" ]; then
        say "ожидание выхода qemu (pid $qpid) перед sha-сверкой"
        for _ in $(seq 1 120); do
            kill -0 "$qpid" 2>/dev/null || break
            sleep 0.5
        done
        sleep 1
    fi
fi

# --- 7. манифест: дописываем хост-часть; базы — read-only ---------------------
{
    printf 'baked_at: %s\n' "$(date -Is)"
    printf 'host_model_source: %s\n' "$model"
    printf 'disks:\n'
    for f in "$BASES"/*.qcow2; do
        printf '  %s: %s\n' "$(basename -- "$f")" "$(sha256sum -- "$f" | awk '{print $1}')"
    done
} >> "$BASES/manifest.yaml"
chmod -R a-w "$BASES"
say "базы read-only: $BASES"
say "ГОТОВО. manifest: $BASES/manifest.yaml; лог: $logf"