#!/bin/bash
# kernel-bootstrap.sh — bootstrap конфигурации ядра per-host с живой системы
# (openspec change kernel-update-automation, задача 3.2, design D3;
# spec system/kernel-config «Bootstrap per-host конфига с живой системы»).
#
# Этапы (режим выполнения):
#   1. backup текущего .config дерева;
#   2. make localyesconfig — конфиг с живой системы (всё текущее железо =y);
#   3. чистка: CONFIG_LOCALVERSION="", debug-опции off,
#      CONFIG_CC_OPTIMIZE_FOR_PERFORMANCE=y;
#   4. make olddefconfig — добивание символов;
#   5. hw-аудит + состояние критичных символов -> отчёт.
#
# Результат: .config в дереве исходников. Далее — в репозитории:
#   tools/normalize-kernel-config.py <.config> -o roles/kernel/defconfig/<host>.config
#   hw-аудит отчёта -> перечень NIC/драйверов для чек-листа =y (задача 3.5)
#   -> коммит в git (коммит LLM/оператора; автосинка хост->git запрещена).
#
# Режимы:
#   --dry-run              только отчёт (hw-аудит + состояние символов + план);
#                          НИКАКИХ мутаций: localyesconfig/olddefconfig не запускаются;
#   --tree <path>          дерево исходников (default: /usr/src/linux);
#   --config-out <path>    скопировать итоговый .config в файл (real-run);
#   --critical-symbols "A B C"
#                          добавить символы (без префикса CONFIG_) к базовому
#                          чек-листу отчёта.
#
# Коды возврата: 0 — успех; 1 — ошибка выполнения; 2 — ошибка аргументов.
set -euo pipefail

TREE=/usr/src/linux
DRY_RUN=0
CONFIG_OUT=""
EXTRA_CRITICAL=""

log() { printf '[bootstrap] %s\n' "$*"; }
die() { printf '[bootstrap] ОШИБКА: %s\n' "$*" >&2; exit 1; }

usage() {
    sed -n '2,30p' "$0" | sed 's/^# \{0,1\}//'
    exit 2
}

while [ $# -gt 0 ]; do
    case "$1" in
        --dry-run) DRY_RUN=1; shift ;;
        --tree) TREE="${2:?--tree требует путь}"; shift 2 ;;
        --config-out) CONFIG_OUT="${2:?--config-out требует путь}"; shift 2 ;;
        --critical-symbols) EXTRA_CRITICAL="${2:?--critical-symbols требует список}"; shift 2 ;;
        -h|--help) usage ;;
        *) die "неизвестный аргумент: $1 (см. --help)" ;;
    esac
done
if [ -n "$EXTRA_CRITICAL" ]; then
    read -ra EXTRA_ARR <<< "$EXTRA_CRITICAL"
    CRITICAL_ALL+=("${EXTRA_ARR[@]}")
fi

# Базовый чек-лист критичных символов (design D4; принудительная проверка —
# задача 3.5, здесь — информационное состояние в отчёте).
CRITICAL_BASE=(BTRFS_FS SATA_AHCI NVME_CORE USB_XHCI_HCD USB_XHCI_PCI)
CRITICAL_ALL=("${CRITICAL_BASE[@]}")

require_cmd() {
    command -v "$1" >/dev/null 2>&1 || die "нет команды: $1"
}

# Состояние символа через scripts/config дерева (--file; пустой вывод = не задан).
config_state() {
    local file="$1" sym="$2"
    "$TREE/scripts/config" --file "$file" --state "CONFIG_$sym" 2>/dev/null || true
}

report_symbols() {
    local file="$1"
    log "--- Состояние символов чистки (ожидаемо: LOCALVERSION='', debug off, PERF=y):"
    local sym
    for sym in LOCALVERSION LOCALVERSION_AUTO DEBUG_INFO DEBUG_KERNEL \
               CC_OPTIMIZE_FOR_PERFORMANCE CC_OPTIMIZE_FOR_SIZE; do
        printf '[bootstrap]   CONFIG_%s = %s\n' "$sym" "$(config_state "$file" "$sym")"
    done
    log "--- Базовый критичный чек-лист (=y обязателен, design D4):"
    for sym in "${CRITICAL_ALL[@]}"; do
        printf '[bootstrap]   CONFIG_%s = %s\n' "$sym" "$(config_state "$file" "$sym")"
    done
}

# Аппаратный аудит — только read-only команды (допустим и в --dry-run).
hw_audit() {
    log "--- hw-аудит: CPU"
    if command -v lscpu >/dev/null 2>&1; then
        LC_ALL=C lscpu | grep -E '^(Architecture|Model name|CPU op-mode|Thread|Core|Socket|Vendor ID)' || true
    else
        log "lscpu отсутствует — пропуск"
    fi
    log "--- hw-аудит: PCI (сеть/накопители/USB, с привязкой драйверов)"
    if command -v lspci >/dev/null 2>&1; then
        LC_ALL=C lspci -k 2>/dev/null | grep -B1 -A2 -E 'Ethernet|Network controller|SATA|RAID bus|Non-Volatile|USB' || true
    else
        log "lspci отсутствует — пропуск"
    fi
    log "--- hw-аудит: активные модули (первое слово, уникальные)"
    if command -v lsmod >/dev/null 2>&1; then
        lsmod | awk 'NR>1 {print $1}' | sort -u | tr '\n' ' '; printf '\n'
    else
        log "lsmod отсутствует — пропуск"
    fi
    log "--- hw-аудит: running kernel"
    log "uname -r: $(uname -r)"
}

do_run() {
    require_cmd make
    [ -x "$TREE/scripts/config" ] || die "нет $TREE/scripts/config — дерево не готово"
    [ -f "$TREE/.config" ] || log "в дереве нет .config — localyesconfig создаст его"

    local backup
    backup="$TREE/.config.bootstrap-backup-$(date +%Y%m%d-%H%M%S)"
    if [ -f "$TREE/.config" ]; then
        cp -p "$TREE/.config" "$backup"
        log "backup: $backup"
    fi

    log "make localyesconfig (в $TREE)"
    # интерактивные промплы kconfig на НОВЫЕ символы (конфиг старее дерева:
    # "(NEW)"-вопросы висят на stdin — итерация 15:08 полигона: прогон завис
    # на SCHED_PROXY_EXEC). Авто-ответ=default (пустая строка) на все промпты;
    # SIGPIPE от yes гасится ||true (pipefail не роняет конвейер).
    { yes '' || true; } | make -C "$TREE" localyesconfig

    log "чистка: LOCALVERSION='', debug off, CC_OPTIMIZE_FOR_PERFORMANCE=y"
    "$TREE/scripts/config" --file "$TREE/.config" --set-str LOCALVERSION ""
    local sym
    for sym in DEBUG_INFO DEBUG_KERNEL; do
        "$TREE/scripts/config" --file "$TREE/.config" --disable "CONFIG_$sym"
    done
    "$TREE/scripts/config" --file "$TREE/.config" --enable CC_OPTIMIZE_FOR_PERFORMANCE

    log "make olddefconfig (добивание символов)"
    make -C "$TREE" olddefconfig

    report_symbols "$TREE/.config"

    if [ -n "$CONFIG_OUT" ]; then
        cp -p "$TREE/.config" "$CONFIG_OUT"
        log "итоговый .config скопирован в: $CONFIG_OUT"
        log "далее в repo: tools/normalize-kernel-config.py $CONFIG_OUT -o roles/kernel/defconfig/<host>.config"
    fi
    log "готово. Коммит в git — вручную (LLM/оператор); хост конфиг более не мутирует."
}

main() {
    [ -d "$TREE" ] || die "дерево исходников не найдено: $TREE (--tree)"
    log "дерево: $TREE (readlink: $(readlink -f "$TREE" 2>/dev/null || echo '?'))"

    if [ "$DRY_RUN" -eq 1 ]; then
        log "РЕЖИМ DRY-RUN: никаких мутаций (localyesconfig/olddefconfig не запускаются)"
        if [ -f "$TREE/.config" ]; then
            report_symbols "$TREE/.config"
        else
            log "в дереве нет .config — отчёт по символам пропущен"
        fi
        hw_audit
        log "план реального прогона:"
        log "  1. backup .config"
        log "  2. make localyesconfig"
        log "  3. чистка: LOCALVERSION='', DEBUG_INFO/DEBUG_KERNEL off, CC_OPTIMIZE_FOR_PERFORMANCE=y"
        log "  4. make olddefconfig"
        log "  5. отчёт символов + hw-аудит выше; нормализация и коммит в git"
        exit 0
    fi

    hw_audit
    do_run
}

main