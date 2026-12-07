#!/bin/bash
# clipboard-sync: зеркалирование текстового содержимого PRIMARY <-> CLIPBOARD.
# change fix-kitty-paste-clipboard-sync (роль hyprland, systemd user-юнит
# clipboard-sync.service; описание — openspec/changes/fix-kitty-paste-clipboard-sync/design.md).
#
# Наблюдение: wl-paste --watch через ext-data-control — единственный канал,
# который Hyprland оповещает безусловно (wl_data_device/zwp_primary_selection
# шлются только сфокусированному клиенту). В watch-режиме wl-paste:
#   - текстовый оффер  -> обработчик получает сырые байты на stdin;
#   - нетекстовый      -> обработчик не вызывается (offered types без text);
#   - пустой буфер     -> обработчик получает пустой stdin (/dev/null).
# Анти-цикл: перед записью сравнение входящего содержимого с целевым буфером,
# читаемым свежим процессом wl-paste (ext-data-control отдаёт текущую
# селекцию новому устройству при bind).
# Флаги: --no-newline существует только у wl-paste (в разовом чтении он
# добавляет хвостовой \n; в watch-режиме не добавляет — флаг для явности);
# у wl-copy такого флага нет, он копирует stdin как есть.

set -u

mirror_to_primary() {
    local src
    src=$(mktemp) || exit 1
    cat > "$src"
    if [ -s "$src" ]; then
        if ! wl-paste -p --no-newline 2>/dev/null | cmp -s - "$src"; then
            wl-copy -p < "$src"
        fi
    fi
    rm -f "$src"
}

mirror_to_clipboard() {
    local src
    src=$(mktemp) || exit 1
    cat > "$src"
    if [ -s "$src" ]; then
        if ! wl-paste --no-newline 2>/dev/null | cmp -s - "$src"; then
            wl-copy < "$src"
        fi
    fi
    rm -f "$src"
}

case "${1:-}" in
    --mirror-to-primary)   mirror_to_primary;   exit ;;
    --mirror-to-clipboard) mirror_to_clipboard; exit ;;
esac

# Режим демона: два наблюдателя; при смерти первого wait -n завершает скрипт,
# и systemd (Restart=always с backoff) перезапускает юнит целиком.
wl-paste --no-newline --watch "$0" --mirror-to-primary &
wl-paste -p --no-newline --watch "$0" --mirror-to-clipboard &
wait -n