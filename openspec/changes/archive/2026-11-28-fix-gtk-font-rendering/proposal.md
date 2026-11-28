# Proposal

## Why

На spc (единственный хост `workstations_wayland`) текст в GTK/Qt/KDE-приложениях нечитаем: каждый штрих букв покрыт оранжево-синими цветовыми полосами («шрифт сжат»). Причина установлена экспериментально (pango/cairo-рендер одного текста с текущим и «чистым» fontconfig при идентичной геометрии даёт 834 цветных пикселя против 0): неуправляемый `~/.config/fontconfig/fonts.conf`, созданный `lxqt-config-appearance`, форсирует LCD-субпиксельный рендер (`rgba=rgb`, `lcdfilter=lcddefault`) и `autohint=true`, а системный `/etc/fonts/conf.d/10-sub-pixel-rgb` это поддерживает. Субпиксельный рендер физически неприменим на двух повёрнутых мониторах (`transform: 3`/`1`) и виден цветным контуром на 4K-панели; Chromium/kitty/waybar его игнорируют, поэтому «ломаются» только GTK/Qt-приложения.

## What Changes

- Роль `wayland` начинает управлять пользовательским fontconfig: шаблон `~/.config/fontconfig/fonts.conf` (antialias, grayscale `rgba=none`, `hinting`/`hintstyle=hintslight`, без `autohint`, без форсирования `dpi`), перезаписывающий файл, созданный `lxqt-config-appearance`.
- Роль `wayland` добавляет системное переопределение `/etc/fonts/local.conf`, отключающее субпиксельный рендер для всех пользователей (без правки symlink'ов `conf.d`, управляемых `eselect fontconfig`).
- Значения сглаживания остаются политикой роли (не темы): тема продолжает задавать только имена/размеры шрифтов.
- Проверка: headless-рендер pango до/после (цветные пиксели → 0), затем `--check --diff` идемпотентность и подтверждение пользователем на живом экране.

## Capabilities

### New Capabilities

(нет)

### Modified Capabilities

- `workstation/wayland`: добавляется требование управляемого fontconfig-сглаживания (пользовательский `~/.config/fontconfig/fonts.conf` шаблоном роли + системное переопределение `/etc/fonts/local.conf`, grayscale AA вместо LCD-субпикселя); существующие требования не меняются.

## Impact

- `roles/wayland/`: новый шаблон `home/fontconfig/fonts.conf.j2`, задача(и) в `tasks/user_part.yaml` (пользовательский файл) и системная задача для `/etc/fonts/local.conf`.
- Хосты: только группа `workstations_wayland` (spc). Файлы `~/.config/gtk-3.0/settings.ini`, `~/.gtkrc-2.0`, `qt6ct.conf` не меняются.
- Риски: `lxqt-config-appearance` может перезаписать пользовательский файл — принимается, следующий прогон роли возвращает управление; X11-хосты (wpc) не затрагиваются.
