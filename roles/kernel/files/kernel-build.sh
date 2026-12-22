#!/bin/bash
# kernel-build.sh — сборка ядра v2 (openspec change kernel-update-automation,
# задача 3.4; design D6 шаг [5], D3, D7; spec system/kernel-config).
#
# Пайплайн:
#   0. make olddefconfig — добивание символов новой версии ядра (.config
#      в дереве развёрнут ролью из git; дрейф .config после сборки — артефакт
#      сборки, не конфиг-дрейф: роль возвращает хост к git-состоянию повторной
#      выкаткой);
#   1. make bzImage modules;
#   2. make modules_install (depmod включительно; /lib/modules/<kver>/build);
#   3. установка в boot-каталог с buildstamp-именами (D7; коллизии rebuild'ов
#      одной версии закрыты): vmlinuz-<kver>-<stamp>, System.map-, config-,
#      initramfs-<kver>-<stamp>.img (dracut);
#   4. гейты валидности:
#      - sha256: дерево (arch/x86/boot/bzImage) == копия в boot-каталоге;
#      - sanity initramfs: размер в [1 МБ, 512 МБ] (D5);
#      - ветка ESP (дерево==/boot==ESP) — скрипт ESP-синхронизации (задача 4.2),
#        этот скрипт её не выполняет и не проверяет;
#   5. retention (kernel-retention.sh): N=2+safety, защита fresh-сборки.
#
# Чего скрипт НЕ делает (границы, D6):
#   - не ставит загрузчик/не генерирует grub.cfg (задачи 4.1/4.2);
#   - не синхронизирует ESP (задача 4.2);
#   - не перезагружает хост (только явное согласие оператора);
#   - не выполняет make install/installkernel (намеренно: installkernel
#     триггерит kernel-install-плагины 90-loaderentry/uki-copy, которые
#     перегенерировали бы grub.cfg в обход генерируемой цепочки из роли).
#
# Флаги:
#   --tree <path>        дерево исходников (default /usr/src/linux)
#   --boot-dir <dir>     boot-каталог (default /boot)
#   --keep <N>           retention N (default 2)
#   --jobs <N>           make -jN (default nproc)
#   --retention <path>   путь к kernel-retention.sh
#                        (default /usr/local/sbin/kernel-retention.sh)
#   --skip-retention     не запускать retention
#   --dry-run            только план (kver, buildstamp, имена, порядок шагов)
#
# Коды возврата: 0 — успех; 1 — провал сборки/гейта; 2 — ошибка аргументов.
set -euo pipefail

TREE=/usr/src/linux
BOOT_DIR=/boot
KEEP=2
JOBS=""
RETENTION=/usr/local/sbin/kernel-retention.sh
SKIP_RETENTION=0
DRY_RUN=0
MIN_INITRAMFS=$((1 * 1024 * 1024))
MAX_INITRAMFS=$((512 * 1024 * 1024))

log() { printf '[kernel-build] %s\n' "$*"; }
die() { printf '[kernel-build] ОШИБКА: %s\n' "$*" >&2; exit 1; }
die_args() { printf '[kernel-build] ОШИБКА: %s\n' "$*" >&2; exit 2; }

while [ $# -gt 0 ]; do
    case "$1" in
        --tree) TREE="${2:?--tree требует путь}"; shift 2 ;;
        --boot-dir) BOOT_DIR="${2:?--boot-dir требует путь}"; shift 2 ;;
        --keep) KEEP="${2:?--keep требует число}"; shift 2 ;;
        --jobs) JOBS="${2:?--jobs требует число}"; shift 2 ;;
        --retention) RETENTION="${2:?--retention требует путь}"; shift 2 ;;
        --skip-retention) SKIP_RETENTION=1; shift ;;
        --dry-run) DRY_RUN=1; shift ;;
        -h|--help) sed -n '2,40p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
        *) die_args "неизвестный аргумент: $1 (см. --help)" ;;
    esac
done

JOBS="${JOBS:-$(nproc)}"
[ -d "$TREE" ] || die_args "дерево исходников не найдено: $TREE (--tree)"
[ -d "$BOOT_DIR" ] || die_args "boot-каталог не найден: $BOOT_DIR (--boot-dir)"
[ -f "$TREE/Makefile" ] || die_args "в $TREE нет Makefile — не дерево ядра"
for c in make dracut sha256sum install stat; do
    command -v "$c" >/dev/null 2>&1 || die_args "нет команды: $c"
done

# Версия ядра: полный KERNELRELEASE (с LOCALVERSION) — имя /lib/modules и имён
# артефактов; fallback — базовый kernelversion с предупреждением.
if [ -f "$TREE/include/config/kernel.release" ]; then
    KVER="$(cat "$TREE/include/config/kernel.release")"
else
    KVER="$(make -s -C "$TREE" kernelversion)"
    log "ПРЕДУПРЕЖДЕНИЕ: include/config/kernel.release отсутствует — kver=$KVER без LOCALVERSION"
fi
[ -n "$KVER" ] || die "не удалось определить версию ядра в $TREE"

BZIMAGE="$TREE/arch/x86/boot/bzImage"

# buildstamp — как в spc-процессе (D7): YYYY_MM_DD-HH_MM_SS.
BUILDSTAMP="$(date +%Y_%m_%d-%H_%M_%S)"
VMLINUZ="$BOOT_DIR/vmlinuz-$KVER-$BUILDSTAMP"
SYSTEM_MAP="$BOOT_DIR/System.map-$KVER-$BUILDSTAMP"
CONFIG_OUT="$BOOT_DIR/config-$KVER-$BUILDSTAMP"
INITRAMFS="$BOOT_DIR/initramfs-$KVER-$BUILDSTAMP.img"

if [ "$DRY_RUN" -eq 1 ]; then
    log "DRY-RUN: план без мутаций"
    log "дерево:      $TREE (readlink: $(readlink -f "$TREE" 2>/dev/null || echo '?'))"
    log "kver:        $KVER"
    log "buildstamp:  $BUILDSTAMP"
    log "артефакты:"
    log "  $VMLINUZ"
    log "  $SYSTEM_MAP"
    log "  $CONFIG_OUT"
    log "  $INITRAMFS"
    log "шаги: olddefconfig -> make -j$JOBS bzImage modules -> modules_install ->"
    log "      установка с buildstamp-именами -> dracut --force ->"
    log "      гейты (sha256 дерево==/boot; initramfs [1МБ,512МБ]) ->"
    if [ "$SKIP_RETENTION" -eq 1 ]; then
        log "      retention: ПРОПУЩЕН (--skip-retention)"
    else
        log "      retention: $RETENTION --boot-dir $BOOT_DIR --keep $KEEP --protect <4 файла>"
    fi
    log "далее (вне скрипта): ESP-синк (4.2), grub cfg (4.1), гейты скилла,"
    log "перезагрузка — только с явного согласия оператора."
    exit 0
fi

log "kver=$KVER buildstamp=$BUILDSTAMP tree=$TREE boot-dir=$BOOT_DIR"

log "шаг 0: make olddefconfig (добивание символов под $KVER)"
make -s -C "$TREE" olddefconfig

log "шаг 1: make -j$JOBS bzImage modules"
make -C "$TREE" -j"$JOBS" bzImage modules
[ -f "$BZIMAGE" ] || die "bzImage не найден после сборки: $BZIMAGE"

log "шаг 2: make modules_install"
make -C "$TREE" modules_install
[ -d "/lib/modules/$KVER" ] || die "/lib/modules/$KVER не появилась после modules_install"

log "шаг 3: установка артефактов с buildstamp-именами (D7)"
install -m 0644 "$BZIMAGE" "$VMLINUZ"
install -m 0644 "$TREE/System.map" "$SYSTEM_MAP"
install -m 0644 "$TREE/.config" "$CONFIG_OUT"

log "шаг 3b: dracut (конфиги — /etc/dracut.conf.d/99-home-it.conf, роль kernel)"
dracut --force "$INITRAMFS" "$KVER"
[ -s "$INITRAMFS" ] || die "dracut не создал initramfs: $INITRAMFS"

log "шаг 4: гейты валидности"
sha_tree="$(sha256sum "$BZIMAGE" | cut -d' ' -f1)"
sha_boot="$(sha256sum "$VMLINUZ" | cut -d' ' -f1)"
if [ "$sha_tree" != "$sha_boot" ]; then
    die "sha256-гейт: дерево ($sha_tree) != /boot ($sha_boot) — остановка, перезагрузка запрещена"
fi
log "sha256-гейт: OK (дерево == $BOOT_DIR == $VMLINUZ): $sha_tree"
# Ветка ESP (tree==/boot==ESP-копии) — после ESP-синхронизации (задача 4.2).

size="$(stat -c%s "$INITRAMFS")"
if [ "$size" -lt "$MIN_INITRAMFS" ] || [ "$size" -gt "$MAX_INITRAMFS" ]; then
    die "sanity-гейт: размер initramfs $size вне диапазона [$MIN_INITRAMFS, $MAX_INITRAMFS] — остановка"
fi
log "sanity-гейт: initramfs $size байт — в диапазоне [1МБ, 512МБ]"

if [ "$SKIP_RETENTION" -eq 1 ]; then
    log "шаг 5: retention ПРОПУЩЕН (--skip-retention)"
else
    [ -x "$RETENTION" ] || [ -f "$RETENTION" ] || die_args "retention-скрипт не найден: $RETENTION"
    log "шаг 5: retention (N=$KEEP, защита fresh-сборки)"
    bash "$RETENTION" --boot-dir "$BOOT_DIR" --keep "$KEEP" \
        --protect "$VMLINUZ" --protect "$INITRAMFS" \
        --protect "$SYSTEM_MAP" --protect "$CONFIG_OUT"
fi

log "готово: $VMLINUZ + $INITRAMFS"
log "далее: ESP-синк (4.2) -> grub cfg (4.1) -> гейты скилла ->"
log "перезагрузка только с явного согласия оператора."