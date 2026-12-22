#!/bin/bash
# scenario-lib.sh — общие хелперы сценариев матрицы полигона
# (openspec change kernel-update-automation, задача 5.5).
#
# Окружение от run.sh: RUN_DIR, MODEL, SSH_PORT, SSH_KEY, REPO_ROOT.
# Hелперы: step/check/guest_ssh/wait_ssh/qmp/guest_reboot/serial_wait/
# serial_send/setup_guest/finish.
#
# guard-замки сценария (spec: деструктивные эксперименты — только на overlay):
#   - все мутации гостя — через ssh в overlay-гостя (базы RO);
#   - QMP-управление — сокетом ТОЛЬКО этого прогона.

: "${RUN_DIR:?scenario-lib: RUN_DIR не задан (запускать через run.sh)}"
: "${MODEL:?scenario-lib: MODEL не задан}"
: "${SSH_PORT:?scenario-lib: SSH_PORT не задан}"
: "${SSH_KEY:?scenario-lib: SSH_KEY не задан}"

LIB_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

SSH_OPTS="-i $SSH_KEY -p $SSH_PORT -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -o ConnectTimeout=5 -o BatchMode=yes"
FAILURES=0

step() { printf '[step %s] %s\n' "$(date +%H:%M:%S)" "$*"; }

# check <описание> <команда...> — PASS/FAIL в лог; FAIL инкрементирует счётчик
check() {
    local desc="$1"; shift
    if "$@"; then
        printf '[PASS] %s\n' "$desc"
    else
        printf '[FAIL] %s\n' "$desc"
        FAILURES=$((FAILURES + 1))
    fi
}

check_grep() { # <описание> <regex> <файл>
    local desc="$1" pattern="$2" file="$3"
    if grep -qE "$pattern" "$file" 2>/dev/null; then
        printf '[PASS] %s\n' "$desc"
    else
        printf '[FAIL] %s (в %s нет /%s/)\n' "$desc" "$file" "$pattern"
        FAILURES=$((FAILURES + 1))
    fi
}

guest_ssh() {
    # shellcheck disable=SC2029,SC2086  #_opts словами и команда намеренно
    # раскрывается на клиенте (ssh "host" "cmd $VAR" — так и задумано)
    ssh $SSH_OPTS "root@127.0.0.1" "$@"
}

wait_ssh() { # [timeout]
    local deadline=$((SECONDS + ${1:-300}))
    while [ $SECONDS -lt $deadline ]; do
        if guest_ssh true 2>/dev/null; then
            return 0
        fi
        sleep 3
    done
    return 1
}

qmp() { # <команда> [json-аргументы]
    python3 - "$RUN_DIR/qmp.sock" "$LIB_DIR" "$@" <<'PY'
import json
import sys

sys.path.insert(0, sys.argv[2])
from qmp import Qmp  # noqa: E402

sock = sys.argv[1]
cmd = sys.argv[3]
args = json.loads(sys.argv[4]) if len(sys.argv) > 4 else {}
q = Qmp(sock)
print(json.dumps(q.cmd(cmd, **args)))
q.close()
PY
}

guest_reboot() {
    # best-effort sync перед сбросом: FAT/ext4 page-cache мог не слиться —
    # жёсткий reset его теряет (урок 22.12: T1 — sed grub.cfg без sync ->
    # GRUB прочитал старый cfg). ssh мёртв -> || true (T8: livecd без ssh,
    # синкается сам в своём сценарном блоке).
    guest_ssh "sync" 2>/dev/null || true
    qmp system_reset >/dev/null
}

# serial_wait <regex> <timeout> — ждёт появления паттерна в serial.log (poll)
serial_wait() {
    local pattern="$1" timeout="${2:-300}"
    local deadline=$((SECONDS + timeout))
    while [ $SECONDS -lt $deadline ]; do
        if grep -qE "$pattern" "$RUN_DIR/serial.log" 2>/dev/null; then
            return 0
        fi
        sleep 2
    done
    return 1
}

serial_send() { # <текст> — короткое подключение к serial-сокету
    python3 - "$RUN_DIR/serial.sock" "$LIB_DIR" "$1" <<'PY'
import sys

sys.path.insert(0, sys.argv[2])
from console import Console

con = Console(sys.argv[1], connect_timeout=10)
con.send(sys.argv[3] + "\n")
con.close()
PY
}

# setup_guest — идемпотентная подготовка гостя к сценариям:
# 1) systemd-сервис очистки recordfail после успешной загрузки
#    (зеркало grub-recordfail-clear production, фаза 7; без него каждая
#    перезагрузка стартует с safety-записи и цепочка не проверяется);
# 2) проверка, что ESP смонтирован (/efi) и grubenv на месте.
setup_guest() {
    step "setup: сервис grub-recordfail-clear + проверка ESP"
    guest_ssh 'bash -s' <<'EOF'
set -eu
mkdir -p /etc/systemd/system
cat > /etc/systemd/system/grub-recordfail-clear.service <<'UNIT'
[Unit]
Description=Clear GRUB recordfail after successful boot
After=local-fs.target
[Service]
Type=oneshot
ExecStart=/usr/bin/grub-editenv /efi/grub/grubenv unset recordfail
[Install]
WantedBy=multi-user.target
UNIT
systemctl daemon-reload
systemctl enable grub-recordfail-clear.service >/dev/null 2>&1 || true
mountpoint -q /efi || mount /efi
test -f /efi/grub/grubenv || /usr/bin/grub-editenv /efi/grub/grubenv create
EOF
}

finish() {
    if [ "$FAILURES" -eq 0 ]; then
        step "СЦЕНАРИЙ ЗЕЛЁНЫЙ"
        exit 0
    fi
    step "СЦЕНАРИЙ ПРОВАЛЕН: FAIL=$FAILURES"
    exit 1
}