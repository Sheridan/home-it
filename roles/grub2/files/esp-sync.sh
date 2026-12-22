#!/bin/bash
# esp-sync.sh — синхронизация копий kernel+initramfs на загрузочные флешки
# (openspec change kernel-update-automation, задача 4.2; design D1/D7/D8;
# spec system/boot-layout «/boot на btrfs — единственный источник правды,
# ESP — загрузчик и страховочный слой» и «Все операции с загрузочными
# носителями — только по серийнику/by-id»).
#
# Пайплайн (real-run):
#   1. резолв целей: только /dev/disk/by-id/... (пути sdX ОТВЕРГАЮТСЯ — D8);
#      by-id диска целиком -> единственный раздел (иначе ошибка: «уточните
#      by-id раздела»); by-id раздела (-partN) — как есть;
#   2. монтирование каждой флешки в свой tmpdir (по очереди; trap: umount
#      при любом выходе);
#   3. rsync -a перечисленных --file копий из boot-dir в copies-dir флешки;
#   4. sha256-сверка: копия на каждой флешке == источник в boot-dir
#      (расхождение = ПРОВАЛ — «расхождение = стоп пайплайна», design Risks);
#   5. при двух и более целях: diff -r <цель1> <цель2> — идентичность копий
#      (spec: «обе флешки — идентичные копии»);
#   6. --prune: удаление на флешках копий vmlinuz-*/initramfs-*, которых нет
#      в списке --file (кроме --protect). КОНТРАКТ: --prune вызывается только
#      после пост-ребутной валидности (workflow [8]); в самом прогоне обновления
#      safety-копии на ESP не перезаписываются и не удаляются (rsync трогает
#      только перечисленные имена) — spec: «safety-копии на ESP MUST быть
#      недоступны для перезаписи процессом обновления до успешной валидности».
#   7. umount (trap), сводка.
#
# --dry-run: печатает план (резолв целей, монтирования, rsync, сверки, prune),
# НИЧЕГО не мутирует и НЕ монтирует.
#
# Флаги:
#   --boot-dir <dir>     источник правды (default /boot)
#   --file <name>        имя копии относительно boot-dir (повторяемо, >=1)
#   --target <by-id>     флешка /dev/disk/by-id/... (повторяемо, >=1)
#   --copies-dir <dir>   каталог на флешке для копий (default /)
#   --protect <name>     имя не удалять при --prune (повторяемо)
#   --prune              ротация: удалить лишние копии на флешках (см. контракт)
#   --dry-run            план без мутаций
#
# Коды возврата: 0 — успех; 1 — провал сверки/операции; 2 — ошибки аргументов.
set -euo pipefail

BOOT_DIR=/boot
COPIES_DIR="/"
DO_PRUNE=0
DRY_RUN=0
FILES=()
TARGETS=()
PROTECT=()

log() { printf '[esp-sync] %s\n' "$*"; }
die() { printf '[esp-sync] ОШИБКА: %s\n' "$*" >&2; exit 2; }
die_fail() { printf '[esp-sync] ПРОВАЛ: %s\n' "$*" >&2; exit 1; }

while [ $# -gt 0 ]; do
    case "$1" in
        --boot-dir) BOOT_DIR="${2:?--boot-dir требует путь}"; shift 2 ;;
        --file) FILES+=("${2:?--file требует имя}"); shift 2 ;;
        --target) TARGETS+=("${2:?--target требует by-id путь}"); shift 2 ;;
        --copies-dir) COPIES_DIR="${2:?--copies-dir требует путь}"; shift 2 ;;
        --protect) PROTECT+=("${2:?--protect требует имя}"); shift 2 ;;
        --prune) DO_PRUNE=1; shift ;;
        --dry-run) DRY_RUN=1; shift ;;
        -h|--help) sed -n '2,45p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
        *) die "неизвестный аргумент: $1 (см. --help)" ;;
    esac
done

[ ${#FILES[@]} -ge 1 ] || die "нужен хотя бы один --file"
[ ${#TARGETS[@]} -ge 1 ] || die "нужна хотя бы одна цель --target"
[ -d "$BOOT_DIR" ] || die "boot-каталог не найден: $BOOT_DIR"
for c in rsync sha256sum mount umount lsblk mktemp diff; do
    command -v "$c" >/dev/null 2>&1 || die "нет команды: $c"
done
for f in "${FILES[@]}"; do
    [ -f "$BOOT_DIR/$f" ] || die "нет файла в boot-dir: $BOOT_DIR/$f"
done

# Нормализация copies-dir: «/», «», «/boot/» -> «boot».
COPIES_NORM="${COPIES_DIR#/}"
COPIES_NORM="${COPIES_NORM%/}"

# Резолв by-id -> устройство-раздел (D8: только by-id; sdX запрещены).
resolve_target() {
    local path="$1"
    case "$path" in
        /dev/disk/by-id/*) ;;
        *) die "цель должна быть by-id (D8, sdX запрещены): $path" ;;
    esac
    [ -e "$path" ] || die "цель не существует: $path"
    local real pkname children n
    real="$(readlink -f -- "$path")"
    # -d — без дочерних устройств: lsblk по умолчанию печатает дерево
    # (диск + разделы), из-за чего PKNAME/NAME давали бы «лишние» строки.
    pkname="$(lsblk -rdno PKNAME "$real" 2>/dev/null || true)"
    if [ -n "$pkname" ]; then
        # уже раздел (by-id ...-partN) — берём канонический путь как есть
        printf '%s\n' "$real"
        return
    fi
    children="$(lsblk -rn -o NAME "$real" 2>/dev/null | tail -n +2 || true)"
    n="$(printf '%s\n' "$children" | grep -c . || true)"
    if [ "$n" -eq 1 ]; then
        printf '/dev/%s\n' "$children"
    elif [ "$n" -eq 0 ]; then
        die "на $path нет разделов — уточните цель"
    else
        die "на $path несколько разделов — уточните by-id раздела (-partN)"
    fi
}

# Монтирования для trap-очистки (вызывается через trap umount_all EXIT).
MOUNTS=()
# shellcheck disable=SC2329  # функция вызывается через trap (косвенно)
umount_all() {
    local m
    for m in ${MOUNTS[@]+"${MOUNTS[@]}"}; do
        umount "$m" 2>/dev/null || log "ВНИМАНИЕ: не размонтировано: $m"
    done
    rmdir ${MOUNTS[@]+"${MOUNTS[@]}"} 2>/dev/null || true
}
if [ "$DRY_RUN" -eq 0 ]; then
    trap umount_all EXIT
fi

log "режим: $([ "$DRY_RUN" -eq 1 ] && echo 'DRY-RUN (план без мутаций)' || echo 'REAL')"
log "boot-dir: $BOOT_DIR; copies-dir: /$COPIES_NORM; файлы: ${FILES[*]}"
[ "$DO_PRUNE" -eq 1 ] && log "PRUNE: включён (контракт: только после пост-ребутной валидности!)"

# 1. Резолв целей.
DEVS=()
MOUNT_POINTS=()
for t in "${TARGETS[@]}"; do
    dev="$(resolve_target "$t")"
    log "цель: $t -> $dev"
    DEVS+=("$dev")
done

if [ "$DRY_RUN" -eq 1 ]; then
    # План: без монтирования.
    for i in "${!DEVS[@]}"; do
        mp="/tmp/esp-sync-plan-$i"
        MOUNT_POINTS+=("$mp")
        log "план: mount ${DEVS[$i]} $mp"
        for f in "${FILES[@]}"; do
            log "план: rsync -a $BOOT_DIR/$f -> $mp/${COPIES_NORM:+$COPIES_NORM/}$f"
        done
        for f in "${FILES[@]}"; do
            log "план: sha256-сверка $mp/${COPIES_NORM:+$COPIES_NORM/}$f == $BOOT_DIR/$f"
        done
        if [ "$DO_PRUNE" -eq 1 ]; then
            log "план: prune vmlinuz-*/initramfs-* вне списка (${FILES[*]}) и protect (${PROTECT[*]:-—}) на $mp"
        fi
    done
    if [ "${#DEVS[@]}" -ge 2 ]; then
        log "план: diff -r ${MOUNT_POINTS[0]}/${COPIES_NORM} ${MOUNT_POINTS[1]}/${COPIES_NORM} (идентичность ESP#1<->ESP#2)"
    else
        log "ВНИМАНИЕ: цель одна — diff -r идентичности флешек невозможен (нужно >=2)"
    fi
    log "план: umount всех целей"
    log "DRY-RUN завершён: никаких мутаций не выполнено"
    exit 0
fi

# 2. Монтирование по очереди.
for i in "${!DEVS[@]}"; do
    mp="$(mktemp -d /tmp/esp-sync.XXXXXX)"
    mount "${DEVS[$i]}" "$mp"
    MOUNTS+=("$mp")
    MOUNT_POINTS+=("$mp")
    log "mounted: ${DEVS[$i]} -> $mp"
done

# 3. rsync копий.
for i in "${!DEVS[@]}"; do
    mp="${MOUNT_POINTS[$i]}"
    if [ -n "$COPIES_NORM" ]; then
        mkdir -p "$mp/$COPIES_NORM"
    fi
    for f in "${FILES[@]}"; do
        rsync -a "$BOOT_DIR/$f" "$mp/${COPIES_NORM:+$COPIES_NORM/}"
        log "rsync: $f -> ${MOUNT_POINTS[$i]}/${COPIES_NORM:+$COPIES_NORM/}"
    done
done

# 4. sha256-сверка с источником.
for i in "${!DEVS[@]}"; do
    mp="${MOUNT_POINTS[$i]}"
    for f in "${FILES[@]}"; do
        sha_src="$(sha256sum "$BOOT_DIR/$f" | cut -d' ' -f1)"
        sha_dst="$(sha256sum "$mp/${COPIES_NORM:+$COPIES_NORM/}$f" | cut -d' ' -f1)"
        if [ "$sha_src" != "$sha_dst" ]; then
            die_fail "sha256-сверка: $f на ${DEVS[$i]} ($sha_dst) != $BOOT_DIR/$f ($sha_src) — пайплайн остановлен"
        fi
        log "sha256 OK: $f (${DEVS[$i]})"
    done
done

# 5. Идентичность ESP#1<->ESP#2.
if [ "${#DEVS[@]}" -ge 2 ]; then
    if ! diff -r "${MOUNT_POINTS[0]}/${COPIES_NORM}" "${MOUNT_POINTS[1]}/${COPIES_NORM}" > /tmp/esp-sync-diff.out 2>&1; then
        cat /tmp/esp-sync-diff.out >&2
        die_fail " ESP#1 и ESP#2 НЕ идентичны (diff -r) — пайплайн остановлен"
    fi
    log "diff -r: ESP#1 <-> ESP#2 идентичны"
    rm -f /tmp/esp-sync-diff.out
else
    log "ВНИМАНИЕ: цель одна — проверка идентичности флешек пропущена"
fi

# 6. prune (ротация) — только по явному флагу (контракт в шапке).
if [ "$DO_PRUNE" -eq 1 ]; then
    for i in "${!DEVS[@]}"; do
        mp="${MOUNT_POINTS[$i]}"
        for f in "$mp/${COPIES_NORM:+$COPIES_NORM/}"vmlinuz-* "$mp/${COPIES_NORM:+$COPIES_NORM/}"initramfs-*; do
            [ -e "$f" ] || continue
            base="$(basename -- "$f")"
            keep=0
            for want in "${FILES[@]}"; do
                [ "$base" = "$want" ] && keep=1 && break
            done
            if [ "$keep" -eq 0 ]; then
                for prot in ${PROTECT[@]+"${PROTECT[@]}"}; do
                    [ "$base" = "$prot" ] && keep=1 && break
                done
            fi
            if [ "$keep" -eq 0 ]; then
                rm -f -- "$f"
                log "prune: удалён $base (${DEVS[$i]})"
            fi
        done
    done
fi

log "ИТОГ: OK — ${#FILES[@]} файл(ов) синхронизирован(ы) на ${#DEVS[@]} флешк(у/и); umount через trap"
exit 0