#!/bin/bash
# clipboard-sync: зеркалирование текстового содержимого PRIMARY <-> CLIPBOARD.
# change fix-kitty-paste-clipboard-sync (роль hyprland, systemd user-юнит
# clipboard-sync.service; описание — openspec/changes/archive/2026-12-07-fix-kitty-paste-clipboard-sync/design.md).
#
# Наблюдение: wl-paste --watch через ext-data-control — единственный канал,
# который Hyprland оповещает безусловно (wl_data_device/zwp_primary_selection
# шлются только сфокусированному клиенту). В watch-режиме wl-paste:
#   - текстовый оффер  -> обработчик получает сырые байты на stdin;
#   - нетекстовый      -> обработчик не вызывается (offered types без text);
#   - пустой буфер     -> обработчик получает пустой stdin (/dev/null).
# Анти-цикл: демон запоминает в state-файле, что записал в целевой буфер, и
# пропускает эхо с тем же содержимым. Чтение целевого буфера через wl-paste
# не используется намеренно: Hyprland 0.57.2 сбрасывает состояние primary
# при установке от XWayland-окон (design.md, Risks), свежие чтения дают пусто,
# и read-based guard зацикливался (шторм offer'ов, рост CPU композитора;
# подтверждено 2026-12-07). State-файлы раздельны по направлениям — гонки нет.
# Флаги: --no-newline существует только у wl-paste (в разовом чтении он
# добавляет хвостовой \n; в watch-режиме не добавляет — флаг для явности);
# у wl-copy такого флага нет, он копирует stdin как есть.

set -u

STATE_DIR="${XDG_STATE_HOME:-$HOME/.local/state}/hypr"
PRIMARY_STATE="$STATE_DIR/clipboard-sync.last-primary"
CLIPBOARD_STATE="$STATE_DIR/clipboard-sync.last-clipboard"

mkdir -p "$STATE_DIR"

mirror_to_primary() {
    local src
    src=$(mktemp) || exit 1
    cat > "$src"
    if [ -s "$src" ]; then
        # фиксируем наблюдение: CLIP сейчас содержит $src. State-файлы = «что лежит
        # в буфере». Без этой записи обратное зеркало (P→C) не знает, что CLIP уже
        # актуален, и при быстрых сменах (выделение в XWayland-VSCode) гоняет буферы
        # в пинг-понг: каждый лишний обратный шаг перезаписывает буфер и ломает
        # чтение (плюс сброс primary у XWayland — Risks), контент не сходится и
        # state-guard не срабатывает (raz приходит разный обрывок) → шторм wl-copy.
        cp -f "$src" "$CLIPBOARD_STATE.tmp" 2>/dev/null && mv -f "$CLIPBOARD_STATE.tmp" "$CLIPBOARD_STATE"
        # эхо собственного зеркала: это содержимое уже записано в primary
        if ! cmp -s "$src" "$PRIMARY_STATE" 2>/dev/null; then
            # прижившиеся wl-copy -p: Hyprland 0.57.2 не рассылает old-владельцу
            # primary «selection lost» (тот же баг, что и сброс состояния — Risks),
            # поэтому каждый сервер переживает замену и копится. Новый wl-copy -p
            # ниже всё равно становится владельцем, так что снятие старых безопасно
            # и ограничивает утечку одним текущим сервером. Ключ -x (точное
            # совпадение всей cmdline) критичен: без него паттерн-подстрока задела
            # бы любой процесс, где «wl-copy -p» встречается в аргументах (скрипты,
            # grep, чужие шеллы). Наблюдатели (wl-paste -p) и clipboard-зеркала
            # (wl-copy без -p) под точное совпадение «wl-copy -p» не попадают.
            pkill -xf "wl-copy -p" 2>/dev/null
            if wl-copy -p < "$src"; then
                cp -f "$src" "$PRIMARY_STATE.tmp" && mv -f "$PRIMARY_STATE.tmp" "$PRIMARY_STATE"
            fi
        fi
    fi
    rm -f "$src"
}

mirror_to_clipboard() {
    local src
    src=$(mktemp) || exit 1
    cat > "$src"
    if [ -s "$src" ]; then
        # фиксируем наблюдение: PRIMARY сейчас содержит $src (симметрично
        # mirror_to_primary — защита от пинг-понга при быстрых сменах)
        cp -f "$src" "$PRIMARY_STATE.tmp" 2>/dev/null && mv -f "$PRIMARY_STATE.tmp" "$PRIMARY_STATE"
        # эхо собственного зеркала: это содержимое уже записано в clipboard
        if ! cmp -s "$src" "$CLIPBOARD_STATE" 2>/dev/null; then
            if wl-copy < "$src"; then
                cp -f "$src" "$CLIPBOARD_STATE.tmp" && mv -f "$CLIPBOARD_STATE.tmp" "$CLIPBOARD_STATE"
            fi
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