#!/bin/bash
# kernel-retention.sh — управляемое retention-удержание загрузочных артефактов
# в boot-каталоге (openspec change kernel-update-automation, задачи 3.4/4.3;
# design D7; spec system/boot-layout «Retention ядер и initramfs...»).
#
# Политика (D7): N=2 последних сборки (vmlinuz-<kver>-<buildstamp>) + safety —
# последняя сборка предыдущей версии ядра (запись 2 grub-цепочки).
# Никогда не удаляются:
#   - файлы, явно переданные через --protect (свежая сборка, ESP-копии и пр.);
#   - legacy-артефакты running-ядра (по умолчанию uname -r): kernel-<kver>,
#     vmlinuz-<kver>, config-/System.map-<kver>, initramfs[-genkernel]-<kver>.
# Кандидаты на удаление:
#   - сборки сверх политики N+safety;
#   - legacy-артефакты не-running версий (кладбище spc/ai/gate до фазы 7);
#   - артефакты с суффиксами .bak-* и .old (кладбище ручных копий).
# Файлы вне паттернов (grub/, *-uc.img, lost+found, ...) не трогаются.
#
# Вызов из kernel-build.sh: после установки новой сборки, с --protect файлов
# новой сборки. Самостоятельный вызов (задача 4.3, фаза 7.2): сначала --dry-run,
# план — оператору, затем реальный прогон.
#
# Флаги:
#   --boot-dir <dir>   boot-каталог (default /boot; для тестов — фиктивный)
#   --keep <N>         число последних сборок (default 2)
#   --kver <kver>      «running» ядро (default uname -r; для тестов)
#   --protect <path>   не удалять (можно несколько раз)
#   --dry-run          печатать план, ничего не удалять
#
# Коды возврата: 0 — успех; 2 — ошибка аргументов/каталога.
set -euo pipefail

BOOT_DIR=/boot
KEEP=2
RUNNING_KVER=""
DRY_RUN=0
PROTECT_FILES=()

log() { printf '[retention] %s\n' "$*"; }
die() { printf '[retention] ОШИБКА: %s\n' "$*" >&2; exit 2; }

while [ $# -gt 0 ]; do
    case "$1" in
        --boot-dir) BOOT_DIR="${2:?--boot-dir требует путь}"; shift 2 ;;
        --keep) KEEP="${2:?--keep требует число}"; shift 2 ;;
        --kver) RUNNING_KVER="${2:?--kver требует версию}"; shift 2 ;;
        --protect) PROTECT_FILES+=("${2:?--protect требует путь}"); shift 2 ;;
        --dry-run) DRY_RUN=1; shift ;;
        -h|--help) sed -n '2,32p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
        *) die "неизвестный аргумент: $1 (см. --help)" ;;
    esac
done

[ -d "$BOOT_DIR" ] || die "каталог не найден: $BOOT_DIR"
[[ "$KEEP" =~ ^[0-9]+$ ]] || die "--keep должен быть числом: $KEEP"
RUNNING_KVER="${RUNNING_KVER:-$(uname -r)}"

# buildstamp — как в spc-процессе: YYYY_MM_DD-HH_MM_SS (lexicographic == chronological)
STAMP_RE='[0-9]{4}_[0-9]{2}_[0-9]{2}-[0-9]{2}_[0-9]{2}_[0-9]{2}'

declare -A PROTECTED=()
for p in ${PROTECT_FILES[@]+"${PROTECT_FILES[@]}"}; do
    [ -e "$p" ] || die "--protect: файл не найден: $p"
    PROTECTED["$(basename -- "$p")"]=1
done

# Классификация файлов (первый проход): собираем сборки для расчёта keep-множества
# и отмечаем legacy running-ядра. Второй проход (план) классифицирует заново.
declare -A BUILD_KVER=()      # "kver|stamp" -> kver (для safety-правила)
declare -A SEEN_BIDS=()       # дедуп: в SORT_KEYS одна запись на build
declare -A LEGACY_KEEP=()     # legacy-ключ -> 1 (keep: running-ядро)
SORT_KEYS=()                  # "stamp|kver|bid" для сортировки сборок

shopt -s nullglob
for f in "$BOOT_DIR"/vmlinuz-* "$BOOT_DIR"/kernel-* "$BOOT_DIR"/initramfs-* \
         "$BOOT_DIR"/System.map-* "$BOOT_DIR"/config-*; do
    base="$(basename -- "$f")"
    [ -f "$f" ] || continue
    [ -n "${PROTECTED[$base]:-}" ] && continue   # защищённые не классифицируем

    case "$base" in
        vmlinuz-*) rest="${base#vmlinuz-}" ;;
        kernel-*) rest="${base#kernel-}" ;;
        initramfs-*) rest="${base#initramfs-}" ;;
        System.map-*) rest="${base#System.map-}" ;;
        config-*) rest="${base#config-}" ;;
        *) continue ;;
    esac

    # кладбище ручных копий: .bak-* и .old — под удаление (кроме --protect)
    if [[ "$rest" == *.bak-* || "$rest" == *.old ]]; then
        continue
    fi
    # суффикс .safety (конвенция bake/полигона: fallback-копия сборки для
    # записи 2 цепочки GRUB) — срезается, чтобы файл маппился на СВОЮ сборку
    # (KEEP_BIDS) и не классифицировался как legacy-мусор (урок матрицы
    # 22.12 18:19: retention удалял .safety базы как «legacy не-running»)
    [[ "$rest" == *.safety ]] && rest="${rest%.safety}"
    [[ "$rest" == *.img ]] && rest="${rest%.img}"

    if [[ "$rest" =~ ^(.+)-($STAMP_RE)$ ]]; then
        kver="${BASH_REMATCH[1]}"
        stamp="${BASH_REMATCH[2]}"
        bid="$kver|$stamp"
        if [ -z "${SEEN_BIDS[$bid]:-}" ]; then
            SEEN_BIDS["$bid"]=1
            BUILD_KVER["$bid"]="$kver"
            SORT_KEYS+=("$stamp|$kver")
        fi
    else
        # legacy без buildstamp: keep только для running-ядра
        if [ "$rest" = "$RUNNING_KVER" ] || [[ "$rest" == genkernel-x86_64-"$RUNNING_KVER"* ]]; then
            LEGACY_KEEP["$rest"]=1
        fi
    fi
done
shopt -u nullglob

# Сборки: сортировка по stamp убыв. Элемент SORT_KEYS — "stamp|kver"
# (в kver нет '|', поэтому разбор по первому разделителю однозначен).
declare -A KEEP_BIDS=()
sorted_bids=()
if [ ${#SORT_KEYS[@]} -gt 0 ]; then
    while IFS= read -r line; do
        [ -n "$line" ] || continue
        s="${line%%|*}"
        k="${line#*|}"
        sorted_bids+=("$k|$s")
    done < <(printf '%s\n' "${SORT_KEYS[@]}" | sort -r)
fi

# safety-версия: самый свежий build второго по свежести отдельного kver.
declare -A SEEN_KVER=()
KVER_ORDER=()
for bid in ${sorted_bids[@]+"${sorted_bids[@]}"}; do
    kver="${BUILD_KVER[$bid]}"
    if [ -z "${SEEN_KVER[$kver]:-}" ]; then
        SEEN_KVER["$kver"]=1
        KVER_ORDER+=("$kver")
    fi
done
SAFETY_BID=""
if [ ${#KVER_ORDER[@]} -ge 2 ]; then
    second="${KVER_ORDER[1]}"
    for bid in ${sorted_bids[@]+"${sorted_bids[@]}"}; do
        if [ "${BUILD_KVER[$bid]}" = "$second" ]; then
            SAFETY_BID="$bid"
            break
        fi
    done
fi

# Keep-множество: top-N сборок + safety.
i=0
for bid in ${sorted_bids[@]+"${sorted_bids[@]}"}; do
    i=$((i + 1))
    if [ $i -le "$KEEP" ] || [ "$bid" = "$SAFETY_BID" ]; then
        KEEP_BIDS["$bid"]=1
    fi
done

# Вывод плана и удаление.
deleted=0
kept=0
plan_delete() {
    local path="$1" reason="$2"
    local base
    base="$(basename -- "$path")"
    if [ -n "${PROTECTED[$base]:-}" ]; then
        log "KEEP   (protect) $base"
        kept=$((kept + 1))
        return
    fi
    log "DELETE ($reason) $base"
    deleted=$((deleted + 1))
    if [ "$DRY_RUN" -eq 0 ]; then
        rm -f -- "$path"
    fi
}

shopt -s nullglob
for f in "$BOOT_DIR"/vmlinuz-* "$BOOT_DIR"/kernel-* "$BOOT_DIR"/initramfs-* \
         "$BOOT_DIR"/System.map-* "$BOOT_DIR"/config-*; do
    base="$(basename -- "$f")"
    [ -f "$f" ] || continue
    if [ -n "${PROTECTED[$base]:-}" ]; then
        log "KEEP   (protect) $base"
        kept=$((kept + 1))
        continue
    fi
    case "$base" in
        vmlinuz-*) rest="${base#vmlinuz-}" ;;
        kernel-*) rest="${base#kernel-}" ;;
        initramfs-*) rest="${base#initramfs-}" ;;
        System.map-*) rest="${base#System.map-}" ;;
        config-*) rest="${base#config-}" ;;
        *) continue ;;
    esac
    if [[ "$rest" == *.bak-* || "$rest" == *.old ]]; then
        plan_delete "$f" "кладбище .bak/.old"
        continue
    fi
    # .safety срезается и ЗДЕСЬ (второй проход): без этого файл не матчит
    # STAMP_RE и уходит в «legacy не-running» (итерация матрицы #2 23.12:
    # первый проход был починен, второй — забыли; T6 FAIL=1)
    [[ "$rest" == *.safety ]] && rest="${rest%.safety}"
    [[ "$rest" == *.img ]] && rest="${rest%.img}"
    if [[ "$rest" =~ ^(.+)-($STAMP_RE)$ ]]; then
        bid="${BASH_REMATCH[1]}|${BASH_REMATCH[2]}"
        if [ -n "${KEEP_BIDS[$bid]:-}" ]; then
            log "KEEP   (retention N=$KEEP+safety) $base"
            kept=$((kept + 1))
        else
            kver="${BUILD_KVER[$bid]}"
            extra=""
            if [ "$kver" = "$RUNNING_KVER" ]; then
                extra="; ВНИМАНИЕ: версия совпадает с running ($RUNNING_KVER) — проверь fallback-цепочку"
            fi
            plan_delete "$f" "сборка сверх retention$extra"
        fi
    else
        if [ -n "${LEGACY_KEEP[$rest]:-}" ]; then
            log "KEEP   (running-ядро $RUNNING_KVER) $base"
            kept=$((kept + 1))
        else
            plan_delete "$f" "legacy не-running версии"
        fi
    fi
done
shopt -u nullglob

log "итог: keep=$kept delete=$deleted (boot-dir=$BOOT_DIR, dry-run=$DRY_RUN)"
[ "$DRY_RUN" -eq 1 ] && log "это был план; реальный прогон — без --dry-run"
exit 0