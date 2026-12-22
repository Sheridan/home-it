#!/bin/bash
# topo.sh — чтение топологий tests/qemu/topologies/<model>.yaml
# (openspec change kernel-update-automation, задача 5.1; design D9).
#
# Зависимости: python3 + pyyaml (как у тестов репозитория).
#
# Использование:
#   source tests/qemu/scripts/lib/topo.sh
#   eval "$(topo_eval ai)"   # -> переменные QTO_*
#
# Плоские переменные после topo_eval <model>:
#   QTO_MODEL, QTO_FIRMWARE, QTO_OVMF_CODE, QTO_OVMF_VARS_TEMPLATE,
#   QTO_CPUS, QTO_MEMORY_MB, QTO_ACCEL,
#   QTO_POOL_DISKS, QTO_POOL_DISK_SIZE, QTO_POOL_SERIAL_PREFIX,
#   QTO_FLASH_COUNT, QTO_FLASH_SIZE, QTO_FLASH_SERIAL_PREFIX,
#   QTO_HOSTFWD_RANGE (вид "22000 22999"),
#   QTO_LIVECD_URL, QTO_LIVECD_SHA256, QTO_STAGE3_URL, QTO_STAGE3_SHA256.
topo_eval() {
    local model="$1"
    local root
    root="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
    python3 - "$root/topologies/${model}.yaml" <<'PY'
import shlex
import sys

import yaml

path = sys.argv[1]
with open(path, encoding='utf-8') as f:
    d = yaml.safe_load(f)


def emit(key, value):
    print("QTO_%s=%s" % (key, shlex.quote(str(value))))


def get(section, key, default=None):
    sec = d.get(section) or {}
    return sec.get(key, default)


emit('MODEL', d['model'])
emit('FIRMWARE', d.get('firmware', 'seabios'))
emit('OVMF_CODE', get('ovmf', 'code', ''))
emit('OVMF_VARS_TEMPLATE', get('ovmf', 'vars_template', ''))
emit('CPUS', get('resources', 'cpus', 6))
emit('MEMORY_MB', get('resources', 'memory_mb', 8192))
emit('ACCEL', get('resources', 'accel', 'kvm'))
emit('POOL_DISKS', get('pool', 'disks', 2))
emit('POOL_DISK_SIZE', get('pool', 'disk_size', '40G'))
emit('POOL_SERIAL_PREFIX', get('pool', 'serial_prefix', 'QTST-POOL'))
emit('FLASH_COUNT', get('flashes', 'count', 2))
emit('FLASH_SIZE', get('flashes', 'size', '2G'))
emit('FLASH_SERIAL_PREFIX', get('flashes', 'serial_prefix', 'QTST-FLASH'))
hr = get('ssh', 'hostfwd_range', [22000, 22999])
emit('HOSTFWD_RANGE', '%s %s' % (hr[0], hr[1]))
for kind in ('livecd', 'stage3'):
    emit(kind.upper() + '_URL', get(kind, 'url', ''))
    emit(kind.upper() + '_SHA256', get(kind, 'sha256', ''))
PY
}