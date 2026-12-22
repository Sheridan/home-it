#!/bin/bash
# fetch-livecd.sh — скачивание livecd ISO и stage3 по URL+sha256 из топологии
# в .qemu/iso/ (openspec change kernel-update-automation, задача 5.2;
# spec tests/qemu-testbed «Bake базовых образов с livecd»).
#
# Использование: tests/qemu/scripts/fetch-livecd.sh <model>
# Повторный запуск не перекачивает (sha256-сверка существующего файла).
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/../../.." && pwd)"
# shellcheck source=/dev/null
source "$SCRIPT_DIR/lib/guards.sh"
# shellcheck source=/dev/null
source "$SCRIPT_DIR/lib/topo.sh"

require_host  # хостовые артефакты: не запускать внутри qemu-гостя

model="${1:-}"
if [ -z "$model" ]; then
    printf 'использование: %s <model> (ai|spc|gate)\n' "$(basename -- "$0")" >&2
    exit 2
fi

eval "$(topo_eval "$model")"

ISO_DIR="$REPO_ROOT/.qemu/iso"
mkdir -p "$ISO_DIR"

fetch_one() {
    local url="$1" sha="$2" fname dest
    fname="$(basename -- "$url")"
    dest="$ISO_DIR/$fname"
    if [ -f "$dest" ]; then
        local have
        have="$(sha256sum -- "$dest" | awk '{print $1}')"
        if [ "$have" = "$sha" ]; then
            printf 'ok (уже скачан, sha256 совпал): %s\n' "$dest"
            return 0
        fi
        printf 'ВНИМАНИЕ: %s существует, но sha256 НЕ совпал (%s != %s) — перекачиваю\n' \
            "$fname" "$have" "$sha" >&2
        rm -f -- "$dest"
    fi
    printf 'скачиваю: %s\n' "$url"
    if ! curl -fL --retry 3 --max-time 3600 -o "$dest.part" -- "$url"; then
        rm -f -- "$dest.part"
        printf 'ошибка скачивания: %s\n' "$url" >&2
        return 1
    fi
    local got
    got="$(sha256sum -- "$dest.part" | awk '{print $1}')"
    if [ "$got" != "$sha" ]; then
        rm -f -- "$dest.part"
        printf 'sha256 НЕ совпал (ожидал %s, получил %s) — файл удалён\n' "$sha" "$got" >&2
        return 1
    fi
    mv -- "$dest.part" "$dest"
    printf 'sha256 OK: %s\n' "$dest"
}

rc=0
fetch_one "$QTO_LIVECD_URL" "$QTO_LIVECD_SHA256" || rc=1
if [ -n "${QTO_STAGE3_URL:-}" ]; then
    fetch_one "$QTO_STAGE3_URL" "$QTO_STAGE3_SHA256" || rc=1
fi
if [ "$rc" -ne 0 ]; then
    printf 'fetch-livecd: провал (см. выше)\n' >&2
    exit 1
fi
printf 'fetch-livecd: %s — ok\n' "$model"