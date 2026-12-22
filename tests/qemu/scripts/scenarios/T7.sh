#!/bin/bash
# T7 — эксперимент GRUB<->btrfs-subvol: три кандидата на multi-device raid1
# (задача 5.7; spec tests/qemu-testbed «T7 выбирает схему GRUB<->btrfs»;
# design D1 Risks; kernel.md §6 инцидента ai).
#
# Кандидаты (main-путь GRUB к ядру на btrfs-пуле):
#   a: верхнеуровневый подтом boot — /boot отдельным subvol FS-tree;
#      GRUB: ($root)/boot/vmlinuz...
#   b: путь через каталог подтома — subvol root виден как каталог FS-tree;
#      GRUB: ($root)/root/boot/vmlinuz... (схема запечённой базы)
#   c: set-default 256 — subvol root помечен default; GRUB читает FS-tree
#      (default-subvol на GRUB не действует) — ожидаемо НЕ работает.
#
# Синтаксис device-spec (урок полигона 22.12): переменная — только ($root);
# голый (root) GRUB парсит как net-устройство («no server is specified»)
# и запись молча падает в меню-цикл.
#
# Критерий победителя (spec): «GRUB reliably видит ядро с FS-tree без
# скрытых состояний» — загрузка с entry=main + отсутствие зависимости от
# default-subvol/доп. монтиований в main-пути.
# Результат: $RUN_DIR/t7-results.txt; в design.md (апендикс) и host_vars
# вносится ПОСЛЕ прогона осознанно (не сценарием).
set -eu
# shellcheck source=/dev/null
source "$REPO_ROOT/tests/qemu/scripts/lib/scenario-lib.sh"

step "T7: старт"
setup_guest
check "ssh гостя доступен" guest_ssh true

KVER="$(guest_ssh 'uname -r')"
STAMP="$(guest_ssh 'ls -1 /boot/vmlinuz-* | grep -v safety | tail -1 | sed -E "s|^/boot/vmlinuz-[^-]+-[^-]+-||; s|\.safety$||"' | tr -d '[:space:]')"
POOL_UUID="$(guest_ssh 'findmnt -no UUID /' | tr -d '[:space:]')"
# shellcheck disable=SC2016  # \$NF/\$2 экранированы намеренно: раскрываются
# awk'ом в госте, а не локальной оболочкой
SUBVOL_ID="$(guest_ssh 'btrfs subvolume list / | awk "\$NF==\"root\" {print \$2}"' | tr -d '[:space:]')"
step "KVER=$KVER STAMP=$STAMP POOL_UUID=$POOL_UUID SUBVOL_ID(root)=$SUBVOL_ID"

BTREE="$(guest_ssh 'btrfs filesystem show | grep -ci "block-group-tree" || true' | tr -d '[:space:]')"
step "block-group-tree: $([ "${BTREE:-0}" != "0" ] && echo да || echo нет)"

RESULTS="$RUN_DIR/t7-results.txt"
{
    echo "T7 GRUB<->btrfs-subvol — $MODEL топология"
    echo "дата: $(date -Is)"
    echo "ядро: $KVER-$STAMP; pool uuid: $POOL_UUID; subvol root id: ${SUBVOL_ID:-?}"
    echo "block-group-tree: $([ "${BTREE:-0}" != "0" ] && echo да || echo нет)"
    echo "---"
} > "$RESULTS"

record() { # <кандидат> < boot-ok|boot-fail> <заметка>
    printf '%s: %s — %s\n' "$1" "$2" "$3" >> "$RESULTS"
    step "T7: $1 => $2 ($3)"
}

# базовый cfg сохраняем (восстановление между кандидатами)
guest_ssh 'mountpoint -q /efi || mount /efi; cp /efi/grub/grub.cfg /root/grub.cfg.t7-bak'

cfg_write_main() { # <kernel-путь> <initramfs-путь> (относительно ($root) = FS-tree)
    local kpath="$1" ipath="$2"
    # Урок 22.12: device-spec в cfg — ($root); chr(36) в теле Python и
    # argv-передача путей обходят тройное экранирование ($ через host-
    # оболочку, guest-оболочку и python); heredoc кавычен — guest не трогает.
    # shellcheck disable=SC2029  # $kpath/$ipath раскрываются намеренно
    guest_ssh "set -e
mountpoint -q /efi || mount /efi
python3 - '$kpath' '$ipath' <<'PY'
import sys
kpath, ipath = sys.argv[1], sys.argv[2]
D = '(' + chr(36) + 'root)'
lines = open('/root/grub.cfg.t7-bak').read().splitlines()
out = []
for ln in lines:
    s = ln.strip()
    if s.startswith('linux ' + D):
        parts = s.split(' ', 2)
        out.append('    linux ' + D + kpath + ' ' + parts[2])
    elif s.startswith('initrd ' + D):
        out.append('    initrd ' + D + ipath)
    else:
        out.append(ln)
open('/efi/grub/grub.cfg', 'w').write('\n'.join(out) + '\n')
PY
grub-script-check /efi/grub/grub.cfg"
}

try_boot() { # <метка> — ребут + проверка entry=main; печатает boot-ok/boot-fail
    guest_reboot
    if wait_ssh 240; then
        local cmdline
        cmdline="$(guest_ssh 'cat /proc/cmdline')"
        case "$cmdline" in
            *qtst.entry=main*) printf 'boot-ok' ;;
            *) printf 'boot-fail (загрузился не main: %s)' "$cmdline" ;;
        esac
    else
        printf 'boot-fail (ssh не поднялся)'
    fi
}

# --- кандидат b: путь через каталог подтома (схема базы) ----------------------
step "T7: кандидат b (базовая схема — уже смонтирована)"
RES_B="$(try_boot)"
record "кандидат-b ((\$root)/root/boot/...)" "$RES_B" "путь через каталог подтома в FS-tree"
# после try_boot гость загружен (main или нет) — для следующего кандидата
# восстанавливаем ssh-доступ: если загрузился не main — чиним через esp-fb
# не нужно: cfg не меняли между b и a кроме main-пути; верим в wait_ssh.

# --- кандидат a: верхнеуровневый подтом boot ----------------------------------
step "T7: кандидат a (создаём subvol boot, копируем артефакты)"
# shellcheck disable=SC2016  # \$ в теле — раскрытие гостевой оболочкой
guest_ssh 'set -e
mount -o subvol=/ "$(findmnt -no SOURCE /)" /mnt 2>/dev/null || mount UUID='"$POOL_UUID"' /mnt
btrfs subvolume create /mnt/boot 2>/dev/null || true
cp /boot/vmlinuz-*'"$KVER"'-'"$STAMP"' /mnt/boot/vmlinuz-test 2>/dev/null || true
cp /boot/initramfs-*'"$KVER"'-'"$STAMP"'.img /mnt/boot/initramfs-test.img 2>/dev/null || true
sync; umount /mnt' || true
cfg_write_main "/boot/vmlinuz-test" "/boot/initramfs-test.img"
RES_A="$(try_boot)"
record "кандидат-a ((\$root)/boot/... верхнеуровневый subvol)" "$RES_A" "требует fstab-монтирования subvol boot в системе"

# восстановление после A: базовый cfg + снос тестового subvol boot (иначе
# кандидат-c будет читать не то /boot, который мы хотим проверить)
guest_ssh 'mountpoint -q /efi || mount /efi; cp /root/grub.cfg.t7-bak /efi/grub/grub.cfg' 2>/dev/null || true
# shellcheck disable=SC2016  # одинарные кавычки намеренны (тело гостевое)
guest_ssh 'set -e
mount -o subvol=/ UUID='"$POOL_UUID"' /mnt
rm -f /mnt/boot/vmlinuz-test /mnt/boot/initramfs-test.img
btrfs subvolume delete /mnt/boot 2>/dev/null || true
sync; umount /mnt' 2>/dev/null || true

# --- кандидат c: set-default подтома (скрытое состояние) ----------------------
step "T7: кандидат c (set-default $SUBVOL_ID)"
if [ -n "$SUBVOL_ID" ]; then
    guest_ssh "set -e
mount -o subvol=/ UUID=$POOL_UUID /mnt
btrfs subvolume set-default $SUBVOL_ID /mnt
sync; umount /mnt" || true
fi
cfg_write_main "/boot/vmlinuz-$KVER-$STAMP" "/boot/initramfs-$KVER-$STAMP.img"
RES_C="$(try_boot)"
record "кандидат-c (set-default $SUBVOL_ID; GRUB читает FS-tree)" "$RES_C" "ожидаемо fail: default-subvol на GRUB не действует"

# --- сброс к базовой схеме b ----------------------------------------------------
guest_ssh 'mountpoint -q /efi || mount /efi; cp /root/grub.cfg.t7-bak /efi/grub/grub.cfg' || true
if [ -n "$SUBVOL_ID" ]; then
    guest_ssh "mount -o subvol=/ UUID=$POOL_UUID /mnt && btrfs subvolume set-default 0 /mnt; umount /mnt" || true
fi

# --- вердикт ---------------------------------------------------------------------
{
    echo "---"
    echo "критерий: GRUB reliably видит ядро с FS-tree без скрытых состояний"
    case "$RES_B" in
        boot-ok*) VERDICT="победитель: кандидат-b — путь (\$root)/<subvol>/boot/... (GRUB видит подтом как каталог FS-tree, скрытых состояний нет)" ;;
        *) VERDICT="ВНИМАНИЕ: базовая схема b не подтвердилась — разбор обязателен ($RES_B)" ;;
    esac
    echo "$VERDICT"
    echo "итог-таблица: b=$RES_B; a=$RES_A; c=$RES_C"
} >> "$RESULTS"
cat "$RESULTS"
check "T7: эксперимент завершён, t7-results.txt записан" test -s "$RESULTS"

finish