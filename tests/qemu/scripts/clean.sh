#!/bin/bash
# clean.sh — откат прогона полигона: остановить qemu, удалить overlay-артефакты
# прогона (openspec change kernel-update-automation, задача 5.4; spec
# tests/qemu-testbed «Прогоны через overlay-файлы с откатом к базе»: удаление
# артефактов прогона возвращает систему в запечённое состояние).
#
# Использование: tests/qemu/scripts/clean.sh <test-id> [...]   # несколько прогонов
#                tests/qemu/scripts/clean.sh --all             # все прогоны
#
# Базовые образы (.qemu/bases/) НЕ трогаются (они read-only и не мутурировали).
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/../../.." && pwd)"
RUNS="$REPO_ROOT/.qemu/runs"

clean_one() {
    local id="$1" dir="$RUNS/$1"
    if [ ! -d "$dir" ]; then
        printf 'clean: нет прогона: %s\n' "$id" >&2
        return 1
    fi
    if [ -f "$dir/qemu.pid" ]; then
        local pid
        pid="$(cat "$dir/qemu.pid")"
        if kill -0 "$pid" 2>/dev/null; then
            printf 'clean: останавливаю qemu (pid %s)\n' "$pid"
            kill "$pid" 2>/dev/null || true
            for _ in $(seq 1 20); do
                kill -0 "$pid" 2>/dev/null || break
                sleep 0.5
            done
            kill -0 "$pid" 2>/dev/null && kill -9 "$pid" 2>/dev/null || true
        fi
    fi
    rm -rf -- "$dir"
    printf 'clean: прогон %s удалён (базы не тронуты)\n' "$id"
}

if [ $# -lt 1 ]; then
    printf 'использование: %s <test-id> [...] | --all\n' "$(basename -- "$0")" >&2
    exit 2
fi

rc=0
if [ "$1" = "--all" ]; then
    [ -d "$RUNS" ] || exit 0
    for d in "$RUNS"/*/; do
        [ -d "$d" ] || continue
        clean_one "$(basename -- "$d")" || rc=1
    done
else
    for id in "$@"; do
        clean_one "$id" || rc=1
    done
fi
exit "$rc"