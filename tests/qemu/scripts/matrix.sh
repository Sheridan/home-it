#!/bin/bash
# matrix.sh — прогон матрицы сценариев полигона (задача 5.5; spec
# tests/qemu-testbed: «Зелёная матрица — предусловие миграции»).
#
# Использование: tests/qemu/scripts/matrix.sh [--topology <model>] [id ...]
#   без id — полный набор UEFI-матрицы: T1 T2 T3 T4 T5 T6 T8 (T7 — отдельный
#   эксперимент GRUB<->btrfs, задача 5.7, в матрицу не входит);
#   --topology  модель баз (default: ai; BIOS-ветка gate — та же матрица);
#   --keep      не удалять артефакты прогонов (для разбора).
#
# Каждый сценарий: свежий overlay из баз -> qemu -> сценарий -> report.json;
# после сценария артефакты удаляются (clean.sh) — следующий старт из чистого
# запечённого состояния (spec: «Проваленный эксперимент не мешает следующему»).
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/../../.." && pwd)"

topology="ai"
keep=0
ids=()
while [ $# -gt 0 ]; do
    case "$1" in
        --topology) topology="$2"; shift 2 ;;
        --keep) keep=1; shift ;;
        -h|--help) sed -n '2,14p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
        *) ids+=("$1"); shift ;;
    esac
done
[ ${#ids[@]} -gt 0 ] || ids=(T1 T2 T3 T4 T5 T6 T8)

BASES="$REPO_ROOT/.qemu/bases/$topology"
[ -d "$BASES" ] || { printf 'matrix: нет баз топологии %s — сначала bake.sh\n' "$topology" >&2; exit 1; }

# livecd ISO для T8 (rescue-носитель) — из .qemu/iso по URL топологии
LIVECD_ISO=""
if printf '%s\n' "${ids[@]}" | grep -qx T8; then
    # shellcheck source=/dev/null
    source "$SCRIPT_DIR/lib/topo.sh"
    eval "$(topo_eval "$topology")"
    LIVECD_ISO="$REPO_ROOT/.qemu/iso/$(basename -- "$QTO_LIVECD_URL")"
    [ -f "$LIVECD_ISO" ] || { printf 'matrix: нет livecd %s — fetch-livecd.sh %s\n' "$LIVECD_ISO" "$topology" >&2; exit 1; }
fi

declare -a RESULTS=()
overall=0
for id in "${ids[@]}"; do
    printf '\n================ MATRIX: %s (topology=%s) ================\n' "$id" "$topology"
    args=("$id" --topology "$topology")
    [ "$id" = "T8" ] && args+=(--cdrom "$LIVECD_ISO" --no-wait)
    # T4/T5 — «холодное отсутствие» диска: QMP-hotplug на SATA/ahci не
    # поддерживается моделью шины qemu (device_del -> «Bus ... does not
    # support hotplugging», урок матрицы 22.12 18:18; см. шапки сценариев и
    # README). T4 omit'ит FLASH-1 (не FLASH-0): гость грузится с ESP1, /efi
    # остаётся смонтируемым; отсутствие ESP2 не фатально (noauto+automount).
    # подстрока сравнивается с basename базы (flash-1.qcow2), НЕ с серийником
    [ "$id" = "T4" ] && args+=(--omit-disk flash-1)
    [ "$id" = "T5" ] && args+=(--omit-disk pool-1)
    rc=0
    "$SCRIPT_DIR/run.sh" "${args[@]}" || rc=$?
    report="$REPO_ROOT/.qemu/runs/$id/report.json"
    status="?(прогон не стартовал)"
    if [ -f "$report" ]; then
        status="$(python3 -c "import json,sys; print(json.load(open(sys.argv[1]))['status'])" "$report" 2>/dev/null || echo '?')"
    fi
    if [ "$rc" -eq 0 ]; then
        RESULTS+=("$id: PASS")
    else
        RESULTS+=("$id: FAIL (rc=$rc, report=$status)")
        overall=1
    fi
    if [ "$keep" -eq 0 ]; then
        "$SCRIPT_DIR/clean.sh" "$id" >/dev/null 2>&1 || true
    else
        printf 'matrix: %s — артефакты сохранены (--keep)\n' "$id"
    fi
done

printf '\n================ MATRIX SUMMARY (topology=%s) ================\n' "$topology"
for r in "${RESULTS[@]}"; do
    printf '%s\n' "$r"
done
if [ "$overall" -eq 0 ]; then
    printf 'MATRIX: ЗЕЛЁНАЯ (предусловие миграции хоста выполнено для этой топологии)\n'
else
    printf 'MATRIX: ЕСТЬ ПРОВАЛЫ — миграция запрещена (spec tests/qemu-testbed)\n'
fi
exit "$overall"