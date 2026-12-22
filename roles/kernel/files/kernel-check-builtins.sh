#!/bin/bash
# kernel-check-builtins.sh — чек-лист built-in политики ядра
# (openspec change kernel-update-automation, задача 3.5; design D4;
# spec system/kernel-config «Политика built-in vs модуль проверяется при
# развёртывании»).
#
# Проверяемые группы (через scripts/config --state):
#   1. Критичные символы =y (--critical "SYM1 SYM2 ...") — путь загрузки:
#      ФС root, контроллеры накопителей, NIC хоста, USB-xHCI. Список
#      per-host из kernel.critical_symbols host_vars (hw-аудит задачи 3.2);
#      базовый набор D4: BTRFS_FS, SATA_AHCI/NVME_CORE (по железу хоста),
#      NIC хоста, USB_XHCI_HCD/USB_XHCI_PCI.
#   2. Политика NOUVEAU по hardware.video (--video nvidia|nouveau|none):
#      - nvidia:  CONFIG_DRM_NOUVEAU=y ЗАПРЕЩЁН (built-in nouveau нельзя
#                 забленить без пересборки — грабля инцидента 2026-12-19);
#                 spec допускает =n или =m; design D4 рекомендует =n;
#      - nouveau: =y запрещён; =m разрешён; символ отсутствует — PASS с
#                 предупреждением (headless-хост, DRM-подсистема выключена,
#                 напр. gate: CONFIG_DRM is not set);
#      - none:    политика не применяется (hardware.video пуст/отсутствует).
#   3. --forbid-y "SYM ..." — символы, которые не должны быть =y
#      (in-tree аналоги out-of-tree модулей; для текущих хостов пусто:
#      у nvidia-drivers/gpu_unlock in-tree аналогов нет, nouveau покрыт
#      политикой видео).
#
# Вызов из роли: после развёртывания defconfig (конфиг в $TREE/.config).
# Самостоятельный вызов (проверка задачи 3.5): против конфигов репозитория
#   roles/kernel/defconfig/<host>.config — read-only, без apply на хост.
#
# Флаги:
#   --tree <path>       дерево исходников (default /usr/src/linux) —
#                       берётся $TREE/scripts/config
#   --config <path>     проверяемый .config (default $TREE/.config)
#   --video <v>         nvidia|nouveau|none (default none)
#   --critical <list>   список символов через пробел (без префикса CONFIG_)
#   --forbid-y <list>   список символов через пробел (не должны быть =y)
#
# Коды возврата: 0 — все проверки пройдены; 1 — нарушения (отчёт); 2 — ошибки
# аргументов/окружения.
set -euo pipefail

TREE=/usr/src/linux
CONFIG=""
VIDEO=none
CRITICAL_LIST=""
FORBID_Y_LIST=""

die() { printf '[check-builtins] ОШИБКА: %s\n' "$*" >&2; exit 2; }
log() { printf '[check-builtins] %s\n' "$*"; }

while [ $# -gt 0 ]; do
    case "$1" in
        --tree) TREE="${2:?--tree требует путь}"; shift 2 ;;
        --config) CONFIG="${2:?--config требует путь}"; shift 2 ;;
        --video) VIDEO="${2:?--video требует значение}"; shift 2 ;;
        --critical) CRITICAL_LIST="${2:?--critical требует список}"; shift 2 ;;
        --forbid-y) FORBID_Y_LIST="${2:?--forbid-y требует список}"; shift 2 ;;
        -h|--help) sed -n '2,40p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
        *) die "неизвестный аргумент: $1 (см. --help)" ;;
    esac
done

case "$VIDEO" in
    nvidia|nouveau|none) ;;
    *) die "--video должен быть nvidia|nouveau|none: $VIDEO" ;;
esac

CONFIG="${CONFIG:-$TREE/.config}"
SCRIPTS_CONFIG="$TREE/scripts/config"
[ -f "$SCRIPTS_CONFIG" ] || die "нет $SCRIPTS_CONFIG — укажите --tree с деревом ядра"
[ -f "$CONFIG" ] || die "нет проверяемого конфига: $CONFIG"

# Состояние символа: «y»/«m» или пусто (символ не задан). scripts/config
# печатает «undef» для отсутствующих символов и «n» для "# CONFIG_X is not
# set" — оба случая считаем «не задан» (EMPTY).
state() {
    local s
    s="$("$SCRIPTS_CONFIG" --file "$CONFIG" --state "CONFIG_$1" 2>/dev/null || true)"
    case "$s" in
        undef|n|"") s="" ;;
    esac
    printf '%s' "$s"
}

failures=0
warnings=0

report_fail() {
    printf '[check-builtins] FAIL: %s\n' "$*" >&2
    failures=$((failures + 1))
}

# 1. Критичные символы — все =y.
# shellcheck disable=SC2086  # намеренное word splitting списка символов
for sym in $CRITICAL_LIST; do
    s="$(state "$sym")"
    if [ "$s" != "y" ]; then
        report_fail "CONFIG_$sym = '${s:-<не задан>}', требуется =y (критичный путь загрузки)"
    fi
done

# 2. Политика NOUVEAU по hardware.video.
s_nouveau="$(state DRM_NOUVEAU)"
case "$VIDEO" in
    nvidia)
        if [ "$s_nouveau" = "y" ]; then
            report_fail "CONFIG_DRM_NOUVEAU=y на nvidia-хосте: built-in nouveau нельзя забленить без пересборки ядра (грабля инцидента 2026-12-19); требование: =n (рекомендация D4) или =m (допуск spec)"
        elif [ "$s_nouveau" = "m" ]; then
            log "WARN: CONFIG_DRM_NOUVEAU=m на nvidia-хосте — spec допускает, D4 рекомендует =n"
            warnings=$((warnings + 1))
        fi
        ;;
    nouveau)
        if [ "$s_nouveau" = "y" ]; then
            report_fail "CONFIG_DRM_NOUVEAU=y на nouveau-хосте: допускается только модуль (=m)"
        elif [ -z "$s_nouveau" ]; then
            log "WARN: CONFIG_DRM_NOUVEAU не задан на nouveau-хосте — DRM-подсистема, вероятно, выключена (headless). PASS по спеке (built-in отсутствует), но если GPU нужен — включите CONFIG_DRM + CONFIG_DRM_NOUVEAU=m"
            warnings=$((warnings + 1))
        fi
        ;;
    none)
        log "политика NOUVEAU не применяется (video=none)"
        ;;
esac

# 3. Запрещённые =y символы (in-tree аналоги out-of-tree).
# shellcheck disable=SC2086  # намеренное word splitting списка символов
for sym in $FORBID_Y_LIST; do
    s="$(state "$sym")"
    if [ "$s" = "y" ]; then
        report_fail "CONFIG_$sym=y — запрещён (out-of-tree аналог хоста должен оставаться модулем)"
    fi
done

if [ "$failures" -gt 0 ]; then
    printf '[check-builtins] ИТОГ: ПРОВАЛ — нарушений: %s, предупреждений: %s (config: %s)\n' \
        "$failures" "$warnings" "$CONFIG" >&2
    printf '[check-builtins] Развёртывание считается неуспешным, сборка ядра не запускается (spec system/kernel-config).\n' >&2
    exit 1
fi
printf '[check-builtins] ИТОГ: OK — нарушений нет, предупреждений: %s (config: %s, video: %s, critical: %s)\n' \
    "$warnings" "$CONFIG" "$VIDEO" "${CRITICAL_LIST:-<пусто>}"
exit 0