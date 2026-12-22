#!/bin/bash
# guards.sh — guard-проверки qemu-полигона tests/qemu
# (openspec change kernel-update-automation, задача 5.1; design D9;
# spec tests/qemu-testbed «Guard-проверки: скрипты не запускаются на
# реальном железе»).
#
# Source'ится гостевыми скриптами (require_qemu + QTST-allowlist) и
# хостовыми скриптами полигона (require_host).
#
# Второй замок полигона: деструктивные операции guest-скриптов — только на
# устройствах с тестовыми серийниками QTST-* из манифеста прогона; на реальном
# хосте таких дисков нет, а реальные серийники (даже совпавшие с by-id
# продакшена) ОТКАЗЫВАЮТСЯ — pattern ^QTST- строгий.

# --- require_qemu: гостевой guard. -----------------------------------------
# Падение при запуске вне qemu (реальное железо / другая ВМ без признака QEMU).
# Признаки (design D9): /sys/class/dmi/id/sys_vendor содержит QEMU
# ИЛИ systemd-detect-virt != none.
require_qemu() {
    local vendor virt
    vendor="$(cat /sys/class/dmi/id/sys_vendor 2>/dev/null || true)"
    case "$vendor" in
        *QEMU*) return 0 ;;
    esac
    if command -v systemd-detect-virt >/dev/null 2>&1; then
        virt="$(systemd-detect-virt 2>/dev/null || echo unknown)"
        case "$virt" in
            kvm|qemu|bochs) return 0 ;;
        esac
    fi
    printf '%s: Этот скрипт предназначен для запуска внутри qemu (отказ: sys_vendor=%s, detect-virt=%s)\n' \
        "$(basename -- "${0:-?}")" "${vendor:-?}" "${virt:-n/a}" >&2
    exit 1
}

# --- require_host: хостовый guard (симметрично). ----------------------------
# Падение при запуске внутри qemu-guest (bake/run/clean/fetch — хостовые).
require_host() {
    local virt=""
    if command -v systemd-detect-virt >/dev/null 2>&1; then
        virt="$(systemd-detect-virt 2>/dev/null || true)"
    fi
    if [ -r /sys/class/dmi/id/sys_vendor ]; then
        case "$(cat /sys/class/dmi/id/sys_vendor 2>/dev/null)" in
            *QEMU*) virt=qemu ;;
        esac
    fi
    if [ -n "$virt" ] && [ "$virt" != "none" ]; then
        printf 'require_host: отказ — запуск внутри виртуальной машины (detect-virt=%s); скрипты полигона выполняются на хосте\n' \
            "$virt" >&2
        exit 1
    fi
    return 0
}

# --- QTST-allowlist: второй замок деструктивных операций. --------------------
# assert_test_disk <serial> — серийник из allowlist QTST-* И присутствует в
# системе; иначе возврат 1 (вызывающий скрипт обязан прервать деструктивную
# операцию). На реальном хосте: любой настоящий серийник НЕ QTST-* -> отказ.
assert_test_disk() {
    local serial="$1"
    if [ -z "$serial" ]; then
        printf 'assert_test_disk: пустой серийник — отказ\n' >&2
        return 1
    fi
    case "$serial" in
        QTST-*) ;;
        *)
            printf 'assert_test_disk: серийник "%s" вне allowlist QTST-* — деструктивная операция запрещена\n' \
                "$serial" >&2
            return 1
            ;;
    esac
    if ! find_disk_by_serial "$serial" >/dev/null 2>&1; then
        printf 'assert_test_disk: диск с серийником "%s" не найден в системе — отказ\n' \
            "$serial" >&2
        return 1
    fi
    return 0
}

# find_disk_by_serial <serial> — резолв /dev/<name> по SERIAL (аналог by-id
# правила D8: буквы sdX не используются; печать — канонический путь).
# Примечание: -l (list) несовместим с -o на e2fsprogs-сборке util-linux —
# без -l: NAME,SERIAL колонки и так плоские, парсим awk по точному совпадению.
find_disk_by_serial() {
    local serial="$1" name
    name="$(lsblk -rno NAME,SERIAL 2>/dev/null | awk -v s="$serial" '$2 == s {print $1; exit}')"
    if [ -z "$name" ]; then
        return 1
    fi
    printf '/dev/%s\n' "$name"
}