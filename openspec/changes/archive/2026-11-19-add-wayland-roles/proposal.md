# Proposal

## Why

На рабочей станции spc выполнен ручной переход с X11 + awesome + PulseAudio на Wayland + Hyprland + ly + PipeWire. Настройки нового стека существуют только на хосте и не воспроизводятся из Ansible. Нужны роли, выносящие этот стек в репозиторий, при этом остальные workstation-хосты (eee-linux, wpc, dlb) остаются на X11-стеке.

## What Changes

- Роли Ничего НЕ устанавливают: установка пакетов (включая шрифты и темы курсоров) остаётся за пользователем. Каждая роль перед деплоем проверяет наличие требуемых пакетов/бинарников (read-only проверка, выполняемая и в check-режиме) и падает с понятным списком отсутствующего.
- Новая роль `wayland` («корни» Wayland-стека): базовые настройки Wayland-сессии — конфиг порталов `~/.config/xdg-desktop-portal/portals.conf` (единственная копия, без дубля в `/etc/xdg`), пользовательские GTK/Qt-темы для wayland-клиентов (перенос функциональности из роли `xorg`); оформление (цвета, шрифты, курсор, иконки, gtk/qt-стили) берётся из темы, задаваемой ролью `hyprland`; проверка наличия xdg-desktop-portal, портала hyprland.
- Новая роль `ly`: деплой `/etc/ly/config.ini` из шаблона с хост-зависимыми параметрами (box_title, язык, цвета), включение юнита `ly@<tty>` (на spc — `ly@tty11`), отключение конфликтующего `getty@<tty>`; проверка наличия `x11-misc/ly`. Ly — точка входа в Wayland-сессию (запуск hyprland через uwsm-desktop entry).
- Новая роль `hyprland`: деплой всего дерева `~/.config/hypr` (lua-конфиги, waybar, dunst, jgmenu, scripts, lib). Все конфиги с переменными — Jinja-шаблоны: мониторы вычисляются из описания в `host_vars/<host>/wayland.yaml` (режимы width/height/rate, позиции left-of/right-of/above по образцу `xorg.yaml`), keybindings/автозапуск/воркспейсы/правила окон — из переменных. Тема оформления — файл `roles/hyprland/defaults/themes/<имя>.yaml` (цвета, шрифты, курсор, gtk/qt-стили, иконки), в host_vars — только имя темы; унифицированная тёмная палитра github-dark вместо разнородных зелёных/красных цветов. Проверка наличия `gui-wm/hyprland`, `uwsm` (сессия запускается ly через `hyprland-uwsm.desktop`), бинарников из автозапуска (waybar, dunst, hyprpaper, hyprshade, jgmenu, blueman и др.).
- Новая роль `kitty`: терминал вынесен из роли `wayland` — `~/.config/kitty/kitty.conf` шаблоном (шрифт и цвета из темы), git-клон `kitty-themes`; проверка наличия `kitty`.
- Новая роль `flameshot`: `~/.config/flameshot/flameshot.ini` (цвета/шорткаты/savePath из переменных, цвета из темы) и модуль `~/.config/hypr/flameshot.lua` (правила окон и bind — из переменных); проверка наличия `flameshot`.
- Пути каталогов (обои `~/wallpapers`, скриншоты) — ansible-переменные; из всех yaml-файлов change удаляются служебные поля `*_note`.
- Новая роль `pipewire`: замена роли `pulseaudio` — деплой системных конфигов: `/etc/pipewire/alsa.conf.d/99-xonar-dgx.conf` (quirk Xonar DGX) и правил `/etc/wireplumber/main.lua.d/*` (дефолтные устройства, приоритеты, отключение HDMI GA104); проверка наличия `pipewire`, `wireplumber` и утилит.
- Инвентарь и плейбук: новая группа `workstations_wayland` (spc) в `inventory.ini`; в `deploy-linux-workstations.yaml` новые роли применяются к членам группы, а `xorg`, `awesome`, `pulseaudio` — условно только к остальным workstation-хостам. Роли X11-стека из репозитория НЕ удаляются.
- Вне рамок ролей (ручное/будущее): установка пакетов, шрифты и курсоры, `nvidia_drm.modeset`, polkit-агент (в текущем стеке не востребован), hypridle/hyprlock, cleanup остатков X11-стека.
- Проверка реализации — только `ansible-playbook --check --diff` на spc; реальный деплой вне рамок change.

## Capabilities

### New Capabilities

- `workstation/wayland`: базовое окружение Wayland-сессии на workstation-хостах («корни» стека) — проверка готовности сессии (пакеты/бинарники портала), конфиг порталов, GTK/Qt-оформление для wayland-клиентов из темы; хост-данные wayland-стека (мониторы в стиле `xorg.yaml`, каталог обоев) в `wayland.yaml`; условия применения Wayland-стека (группа `workstations_wayland`, взаимное исключение с X11-ролями).
- `workstation/ly`: деплой конфигурации и сервиса TUI-дисплей-менеджера ly на целевом хосте (ly запускает Wayland-сессию), с проверкой наличия пакета.
- `workstation/hyprland`: воспроизводимый деплой композитора Hyprland — полное дерево `~/.config/hypr` каждого пользователя из шаблонов; тема оформления в `defaults/themes/` (выбор по имени в host_vars); вычисление раскладки мониторов из `wayland.yaml`; keybindings/автозапуск/воркспейсы/правила окон из переменных; проверка наличия hyprland/uwsm/бинарников автозапуска.
- `workstation/kitty`: конфигурация терминала kitty (шрифт/цвета из темы, тема kitty-themes из git) на Wayland-workstation, проверка наличия бинарника.
- `workstation/flameshot`: конфигурация скриншотера flameshot и его интеграция в Hyprland (правила окон, bind) из переменных, проверка наличия бинарника.
- `workstation/pipewire`: звуковой стек PipeWire/Wireplumber — системные конфигурации ALSA-устройств и политик маршрутизации, заменяющие PulseAudio-конфигурацию на Wayland-хостах, с проверкой наличия пакетов.

### Modified Capabilities

<!-- Нет: существующие specs (gate/*, inventory/merged-vars) не затрагиваются. Требования к условному применению X11-ролей формулируются в новой capability workstation/wayland, поведение X11-хостов не меняется. -->

## Impact

- `inventory.ini` — новая группа `workstations_wayland`.
- `deploy-linux-workstations.yaml` — условное применение ролей (`when: inventory_hostname in group['workstations_wayland']` и обратно).
- Новые каталоги `roles/wayland`, `roles/ly`, `roles/hyprland`, `roles/pipewire`, `roles/kitty`, `roles/flameshot` (tasks/defaults/templates/files по конвенциям репозитория: проверка требований read-only, `user_part.yaml`, `merged_vars`; без portage `install_package`).
- Тема: `roles/hyprland/defaults/themes/github-dark.yaml`.
- Новые `host_vars/spc/wayland.yaml` (мониторы в стиле xorg.yaml, каталог обоев), `host_vars/spc/hyprland.yaml` (имя темы, терминал, keybindings/автозапуск — хост-специфичное), `host_vars/spc/ly.yaml`, `host_vars/spc/pipewire.yaml` (TTY и заголовок ly, устройства звука).
- Хост spc: конфиги ly, hyprland, pipewire начинают управляться Ansible (идемпотентность к текущему состоянию хоста как эталону).
- Роли `xorg`, `awesome`, `pulseaudio` остаются без изменений и продолжают применяться к eee-linux, wpc, dlb.
