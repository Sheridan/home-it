#!/bin/bash
# run.sh — прогон сценария полигона: overlay из баз -> qemu -> inventory ->
# сценарий -> report.json (openspec change kernel-update-automation, задача
# 5.4; spec tests/qemu-testbed «Прогоны через overlay-файлы с откатом к базе»).
#
# Использование: tests/qemu/scripts/run.sh <test-id> [--topology <model>]
#                   [--cdrom <iso>] [--timeout <сек>] [--omit-disk <substr>]
#   <test-id>    идентификатор прогона (T1, T2, ...; сценарий —
#                scripts/scenarios/<test-id>.sh)
#   --topology   модель баз (default: ai)
#   --cdrom      подключить ISO и грузиться с него (сценарий T8: rescue;
#                livecd стартует через -kernel/-initrd/-append с console=ttyS0
#                — ISO grub.cfg без serial-консоли, урок матрицы 22.12 18:19)
#   --timeout    ожидание ssh гостя (default: 300)
#   --omit-disk  не подключать диск(и) с подстрокой в имени баз (T4/T5:
#                «холодное отсутствие» флешки/диска пула — QMP-hotplug на
#                SATA/ahci в qemu не поддерживается, см. README «Уроки»)
#
# Артефакты прогона: .qemu/runs/<id>/: overlays (qcow2 поверх баз RO),
# serial.log, qemu.pid, inventory.ini, scenario.log, steps.log, report.json.
# Откат: scripts/clean.sh <id> (удаление overlay-артефактов — база цела).
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/../../.." && pwd)"
# shellcheck source=/dev/null
source "$SCRIPT_DIR/lib/guards.sh"
# shellcheck source=/dev/null
source "$SCRIPT_DIR/lib/topo.sh"
# shellcheck source=/dev/null
source "$SCRIPT_DIR/lib/vm.sh"

require_host

test_id="${1:-}"; shift || true
topology="ai"
cdrom=""
ssh_timeout=300
no_wait=0
omit_disk=""
while [ $# -gt 0 ]; do
    case "$1" in
        --topology) topology="$2"; shift 2 ;;
        --cdrom) cdrom="$2"; shift 2 ;;
        --timeout) ssh_timeout="$2"; shift 2 ;;
        --omit-disk) omit_disk="$2"; shift 2 ;;
        --no-wait) no_wait=1; shift ;;
        *) printf 'run.sh: неизвестный аргумент: %s\n' "$1" >&2; exit 2 ;;
    esac
done
[ -n "$test_id" ] || { printf 'использование: %s <test-id> [--topology m] [--cdrom iso] [--timeout N]\n' "$(basename -- "$0")" >&2; exit 2; }

eval "$(topo_eval "$topology")"
BASES="$REPO_ROOT/.qemu/bases/$topology"
RUN_DIR="$REPO_ROOT/.qemu/runs/$test_id"
[ -d "$BASES" ] || { printf 'run.sh: нет баз топологии %s — сначала bake.sh\n' "$topology" >&2; exit 1; }
[ -e "$RUN_DIR" ] && { printf 'run.sh: прогон уже существует: %s (clean.sh %s)\n' "$RUN_DIR" "$test_id" >&2; exit 1; }

scenario="$SCRIPT_DIR/scenarios/$test_id.sh"
[ -f "$scenario" ] || { printf 'run.sh: нет сценария: %s\n' "$scenario" >&2; exit 1; }

mkdir -p "$RUN_DIR"

# Остановка qemu при выходе (урок 22.12: после FAIL T1 гость остался жив —
# таймаут ssh сам ВМ не останавливает; прогон не должен переживать run.sh).
# Сначала штатно (QMP system_powerdown — ACPI работает на живой системе),
# затем TERM (гость может висеть в меню GRUB — ACPI там игнорируется).
# shellcheck disable=SC2329  # вызывается через trap EXIT
qemu_stop() {
    local pidf="$RUN_DIR/qemu.pid" pid
    [ -f "$pidf" ] || return 0
    pid="$(cat "$pidf" 2>/dev/null)" || true
    [ -n "$pid" ] || return 0
    kill -0 "$pid" 2>/dev/null || return 0
    if [ -S "$RUN_DIR/qmp.sock" ]; then
        python3 -c '
import sys
sys.path.insert(0, sys.argv[2])
from qmp import Qmp
q = Qmp(sys.argv[1], timeout=3)
q.cmd("system_powerdown")
q.close()
' "$RUN_DIR/qmp.sock" "$SCRIPT_DIR/lib" >/dev/null 2>&1 || true
        for _ in $(seq 1 6); do
            kill -0 "$pid" 2>/dev/null || return 0
            sleep 0.5
        done
    fi
    kill "$pid" 2>/dev/null || true
    for _ in $(seq 1 10); do
        kill -0 "$pid" 2>/dev/null || return 0
        sleep 0.5
    done
    kill -9 "$pid" 2>/dev/null || true
}
trap qemu_stop EXIT

# --- 1. свободный порт из диапазона топологии --------------------------------
read -r port_lo port_hi <<< "$QTO_HOSTFWD_RANGE"
SSH_PORT=""
for ((p = port_lo; p <= port_hi; p++)); do
    if ! ss -ltn "sport = :$p" 2>/dev/null | grep -q LISTEN; then
        SSH_PORT="$p"
        break
    fi
done
[ -n "$SSH_PORT" ] || { printf 'run.sh: нет свободного порта в %s..%s\n' "$port_lo" "$port_hi" >&2; exit 1; }

# --- 2. overlays из баз (базы RO; изменения — только сюда) --------------------
mk_overlay() { # <base.qcow2> <overlay.qcow2>
    qemu-img create -f qcow2 -F qcow2 -b "$1" "$2" >/dev/null
}
# guard: --omit-disk обязан совпасть хотя бы с одной базой (урок матрицы #2
# 23.12 00:32: серийник QTST-FLASH-1 не совпал с basename flash-1.qcow2 —
# диск подключился, сценарий T4 упал на проверке отсутствия)
if [ -n "$omit_disk" ]; then
    found=no
    for f in "$BASES"/pool-*.qcow2 "$BASES"/flash-*.qcow2; do
        case "$(basename -- "$f")" in *"$omit_disk"*) found=yes ;; esac
    done
    [ "$found" = yes ] || { printf 'run.sh: --omit-disk %s: ни одна база не совпала\n' "$omit_disk" >&2; exit 1; }
fi
for f in "$BASES"/pool-*.qcow2 "$BASES"/flash-*.qcow2; do
    b="$(basename -- "$f")"
    if [ -n "$omit_disk" ]; then
        case "$b" in *"$omit_disk"*) continue ;; esac
    fi
    mk_overlay "$f" "$RUN_DIR/$b"
done

# --- 3. qemu ------------------------------------------------------------------
QEMU_ARGS=()
export QEMU_SSH_PORT="$SSH_PORT"
vm_qemu_base_args "$topology" "$RUN_DIR" QEMU_ARGS
vm_firmware_args "$topology" "$RUN_DIR" QEMU_ARGS
# серийник из имени базы (pool-N -> QTST-POOL-N), а НЕ из индекса цикла —
# при --omit-disk нумерация остальных дисков стабильна
attach_disk() { # <base.qcow2> <pool|flash>
    local b serial
    b="$(basename -- "$1")"
    if [ -n "$omit_disk" ]; then
        case "$b" in *"$omit_disk"*) return 0 ;; esac
    fi
    if [ "$2" = pool ]; then
        serial="QTST-POOL-${b#pool-}"; serial="${serial%.qcow2}"
    else
        serial="QTST-FLASH-${b#flash-}"; serial="${serial%.qcow2}"
    fi
    vm_disk_args "$RUN_DIR/$b" "$serial" sata "" QEMU_ARGS
}
for f in "$BASES"/pool-*.qcow2; do attach_disk "$f" pool; done
for f in "$BASES"/flash-*.qcow2; do attach_disk "$f" flash; done
# снапшот для фазы 2 (T8 rescue): disk-boot без cdrom/-kernel/-boot. fw_cfg
# direct-boot (-kernel/-initrd/-append) переживает system_reset — после rescue
# гость перезагрузил бы livecd-ядро, а не диск (урок матрицы #4 23.12 01:52).
# run.sh пишет снапшот в qemu-p2.args; сценарий перезапускает qemu по нему.
QEMU_ARGS_P2=("${QEMU_ARGS[@]}")
if [ -n "$cdrom" ]; then
    vm_cdrom_args "$cdrom" QEMU_ARGS rescue
    QEMU_ARGS+=(-boot order=d)
    # livecd с serial-консолью: в ISO grub.cfg НЕТ console=ttyS0 (урок T8
    # матрицы 22.12 18:19 — serial молчал, сценарий ждал 600s впустую).
    # Как в bake: -kernel/-initrd/-append + извлечение из ISO через xorriso.
    command -v xorriso >/dev/null 2>&1 \
        || { printf 'run.sh: --cdrom требует xorriso\n' >&2; exit 1; }
    mkdir -p "$RUN_DIR/iso-boot"
    xorriso -indev "$cdrom" -osirrox on \
        -extract /boot/gentoo        "$RUN_DIR/iso-boot/vmlinuz" \
        -extract /boot/gentoo.igz    "$RUN_DIR/iso-boot/initrd.img" \
        -extract /boot/grub/grub.cfg "$RUN_DIR/iso-boot/iso-grub.cfg" \
        >/dev/null || { printf 'run.sh: не извлечены загрузочные файлы из ISO\n' >&2; exit 1; }
    CDLABEL="$(sed -n 's/.*CDLABEL=\([^ ]*\).*/\1/p' "$RUN_DIR/iso-boot/iso-grub.cfg" | head -1)"
    [ -n "$CDLABEL" ] || { printf 'run.sh: CDLABEL не найден в ISO grub.cfg\n' >&2; exit 1; }
    QEMU_ARGS+=(
        -kernel "$RUN_DIR/iso-boot/vmlinuz"
        -initrd "$RUN_DIR/iso-boot/initrd.img"
        -append "dokeymap nodhcp root=live:CDLABEL=$CDLABEL rd.live.dir=/ rd.live.squashimg=image.squashfs cdroot console=tty0 console=ttyS0,115200n8"
    )
    # фаза 2 (T8): disk-boot args для перезапуска сценарием (см. снапшот выше)
    {
        printf '# qemu-p2.args — сгенерировано run.sh: фаза 2 (disk-boot) проверки rescue T8\n'
        printf '[ -r %q ] && cp -- %q %q || true\n' \
            "${QTO_OVMF_VARS_TEMPLATE:-}" "${QTO_OVMF_VARS_TEMPLATE:-}" "$RUN_DIR/ovmf-vars.fd"
        printf 'QEMU_P2_ARGS=('
        printf '%q ' "${QEMU_ARGS_P2[@]}"
        printf ')\n'
    } > "$RUN_DIR/qemu-p2.args"
fi
"${QEMU_ARGS[@]}" || { printf 'run.sh: qemu не стартовал\n' >&2; exit 1; }

# --- 4. inventory (ansible — consumer полигона; inventory репо не трогаем) ----
cat > "$RUN_DIR/inventory.ini" <<INV
[qemu]
guest-$topology ansible_host=127.0.0.1 ansible_port=$SSH_PORT ansible_user=root

[qemu:vars]
ansible_ssh_common_args='-o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -o ConnectTimeout=5'
INV

# --- 5. ожидание ssh гостя -----------------------------------------------------
# --no-wait: сценарии, стартующие с livecd (T8) — ssh в livecd нет, сценарий
# управляет прогоном через serial/QMP сам.
ssh_ok=0
if [ "$no_wait" -eq 1 ]; then
    ssh_ok=-1  # не ожидали; сценарий решает сам
else
    deadline=$((SECONDS + ssh_timeout))
    while [ $SECONDS -lt $deadline ]; do
        if ssh -i "$HOME/.ssh/id_ed25519" -p "$SSH_PORT" \
            -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null \
            -o ConnectTimeout=3 -o BatchMode=yes root@127.0.0.1 true 2>/dev/null; then
            ssh_ok=1
            break
        fi
        sleep 3
    done
fi

# --- 6. сценарий ----------------------------------------------------------------
started="$(date -Is)"
rc=0
{
    printf 'run.sh: старт %s (topology=%s ssh_port=%s ssh_ok=%s)\n' "$started" "$topology" "$SSH_PORT" "$ssh_ok"
} | tee "$RUN_DIR/scenario.log"
if [ "$ssh_ok" -eq 1 ] || [ "$ssh_ok" -eq -1 ]; then
    RUN_DIR="$RUN_DIR" MODEL="$topology" SSH_PORT="$SSH_PORT" \
    SSH_KEY="$HOME/.ssh/id_ed25519" REPO_ROOT="$REPO_ROOT" \
        bash "$scenario" >>"$RUN_DIR/scenario.log" 2>&1 || rc=$?
else
    printf 'run.sh: ssh гостя не поднялся за %ss — сценарий не запущен\n' "$ssh_timeout" \
        | tee -a "$RUN_DIR/scenario.log"
    rc=124
fi
finished="$(date -Is)"

# --- 7. report.json --------------------------------------------------------------
python3 - "$RUN_DIR/report.json" "$test_id" "$topology" "$started" "$finished" "$rc" <<'PY'
import json
import sys

path, test_id, topology, started, finished, rc = sys.argv[1:7]
data = {
    "test_id": test_id,
    "topology": topology,
    "started": started,
    "finished": finished,
    "exit_code": int(rc),
    "status": "pass" if int(rc) == 0 else "fail",
}
with open(path, "w", encoding="utf-8") as f:
    json.dump(data, f, ensure_ascii=False, indent=2)
    f.write("\n")
PY

printf 'run.sh: %s -> %s (rc=%d); откат: clean.sh %s\n' \
    "$test_id" "$([ "$rc" -eq 0 ] && echo PASS || echo FAIL)" "$rc" "$test_id"
exit "$rc"