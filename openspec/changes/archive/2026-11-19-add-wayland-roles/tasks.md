# Tasks

## 1. Инвентарь и плейбук

- [x] 1.1 Добавить группу `workstations_wayland` (spc) в `inventory.ini`; проверить `ansible-inventory --graph workstations_wayland`.
- [x] 1.2 В `deploy-linux-workstations.yaml` добавить роли `wayland`, `ly`, `hyprland`, `pipewire` с `when: inventory_hostname in groups['workstations_wayland']` (tags по именам ролей) и обернуть `xorg`, `awesome`, `pulseaudio` инверсным условием; проверить `ansible-playbook deploy-linux-workstations.yaml --syntax-check` и `--list-tasks --limit spc` / `--limit wpc` (spc — новые роли, wpc — старые).

## 2. Роль wayland

- [x] 2.1 Создать `roles/wayland/defaults/main.yaml`: `required_binaries` (xdg-desktop-portal, xdg-desktop-portal-hyprland, kitty), китти в `required_binaries`; `xdg-desktop-portal` и `xdg-desktop-portal-hyprland` — в `required_paths` полными путями `/usr/libexec/...`, т.к. не в PATH); ключ `wayland:` с порталом (`impl: hyprland`), темами GTK/Qt, шрифтами, курсором — значения = текущий spc; проверить загрузку переменных `ansible spc -m debug -a merged_vars.wayland`.
- [x] 2.2 `tasks/main.yaml`: `include_tasks: check.yaml` (по design.md: `command -v` с `check_mode: false`, `changed_when: false`, итоговый `assert` со списком отсутствующего); без portage и без `/etc/xdg/xdg-desktop-portal`; проверить `--list-tasks --limit spc --tags wayland` (нет задач установки) и что `--check` выполняет проверку (не skipped).
- [x] 2.3 `tasks/user_part.yaml` + шаблоны: `xdg-desktop-portal/portals.conf` (единственная копия, как на spc), `gtk-3.0/settings.ini`, `gtkrc-2.0`, gtk-4.0 (при наличии отличий), `qt6ct/qt6ct.conf` полным шаблоном из `merged_vars.wayland`; проверить `--check --diff --limit spc` — отличий от файлов `~sheridan` быть не должно.
- [x] 2.4 Деплой kitty (позже вынесен в отдельную роль kitty — п.7.4): `copy` `files/home/kitty/kitty.conf`, git-клон `git@github.com:dexpota/kitty-themes.git` (фактический remote на spc) c `environment: HOME` с `ignore_errors: "{{ ansible_check_mode }}"`, каталог `.config/kitty`; проверить `--check --diff --limit spc` (kitty.conf без diff) и `--check` без failed.

## 3. Роль ly

- [x] 3.1 Создать `roles/ly/defaults/main.yaml` (`required_binaries: [ly]`, `required_paths` — unit-шаблон `ly@.service`; `ly.tty: tty11`, `box_title`, lang, цвета, клавиши — значения spc) и `host_vars/spc/ly.yaml`; проверить `ansible spc -m debug -a merged_vars.ly`.
- [x] 3.2 `tasks/main.yaml`: `include_tasks: check.yaml` (бинарник `ly`, unit-шаблон; без установки пакета), шаблон `etc/ly/config.ini.j2`, `systemd: ly@{{ merged_vars.ly.tty }} enabled`, `getty@<tty>` `enabled: no`; НЕ включать save.txt/скрипты пакета. Проверить: `--check --diff --limit spc --tags ly` — diff `config.ini` пуст относительно `/etc/ly/config.ini`, `systemctl is-enabled ly@tty11 getty@tty11` даёт `enabled`/`disabled`.

## 4. Роль hyprland

- [x] 4.1 Создать `roles/hyprland/defaults/main.yaml` (`required_binaries`: hyprland, uwsm, hyprctl, hyprpaper, hyprshade, waybar, dunst, jgmenu, blueman-applet, flameshot, kitty, openrazer-daemon, polychromatic-tray-applet; `required_paths`: `/usr/share/wayland-sessions/hyprland-uwsm.desktop`) и `host_vars/spc/hyprland.yaml` с `hyprland.monitors` (DP-1/DP-2/DP-3/HDMI-A-1, режимы/позиции/transform/vrr из текущего monitors.lua) и именами выходов для globals/env; проверить `ansible spc -m debug -a merged_vars.hyprland.monitors`.
- [x] 4.2 `tasks/main.yaml`: `include_tasks: check.yaml` (без portage); проверить `--check --limit spc --tags hyprland` — все проверки проходят на spc, и позитивный сценарий падения: временно отсутствующий бинарник в переменной → `--check` падает assert-ом со списком (без установки чего-либо).
- [x] 4.3 `tasks/user_part.yaml`: каталоги `.config/hypr/{,waybar,dunst,jgmenu,scripts,lib}` и `~/wallpapers`, `copy` статичного дерева `files/home/hypr/**` (снять с текущего spc); проверить `--check --diff --limit spc` — отсутствие diff по всем файлам дерева.
- [x] 4.4 Шаблоны `monitors.lua.j2` и globals в `hyprland.lua.j2` из `merged_vars.hyprland` (monitor_*, WAYLANDDRV_PRIMARY_MONITOR); проверить: отрендеренный diff с `~sheridan/.config/hypr/monitors.lua` пуст (например, `template` в check + ручной diff эталона).

## 5. Роль pipewire

- [x] 5.1 Создать `roles/pipewire/defaults/main.yaml` (`required_binaries`: pipewire, wireplumber, wpctl, easyeffects, alsactl, amixer; pavucontrol исключён — стек чисто pipewire) и `host_vars/spc/pipewire.yaml`: `alsa_conf` (нода Xonar DGX), `wireplumber` (default_nodes, priorities DGX=200/PCH=100, disabled GA104); проверить `ansible spc -m debug -a merged_vars.pipewire`.
- [x] 5.2 `tasks/main.yaml`: `include_tasks: check.yaml` (без установки пакетов), шаблоны `/etc/pipewire/alsa.conf.d/99-xonar-dgx.conf.j2` и `/etc/wireplumber/main.lua.d/{10-default-nodes,10-disable-nvidia,20-priority}.lua.j2`, дистрибутивный conf.d не трогать; проверить `--check --diff --limit spc --tags pipewire` — diff пуст, файл gentoo-* отсутствует в задачах.
- [x] 5.3 Read-only проверка сессии на spc (вне задач роли): `systemctl --user is-enabled pipewire.socket pipewire.service wireplumber.service` — `enabled`; `wpctl status` показывает sink/source Xonar DGX и отсутствие GA104.

## 6. Интеграционная проверка

- [x] 6.1 `ansible-playbook deploy-linux-workstations.yaml --check --diff --limit spc` — пройти без failed (пройденно с `--skip-tags users,telegraf,packages,video,video_processing`: users/telegraf/video/video_processing падают и до изменений — дрейф хоста kdm-группа/telegraf-daemon//opt/bin/nvidia-smi, проверено на baseline `git stash`); зафиксировать diff как ожидаемый при первом применении (создаваемые новые файлы: каталоги, git-клоны kitty-themes), повторов diff на уже существующих файлах быть не должно; ни одна роль не устанавливает пакеты.
- [ ] 6.2 (заблокировано: wpc, eee-linux, dlb недоступны — No route to host; статически проверено `--syntax-check` и `--list-tasks --limit wpc`). Регресс X11-хоста: `--check --diff --limit wpc,eee-linux,dlb` — набор задач и diff идентичны текущему состоянию до изменений (записать вывод сверки).
- [x] 6.3 Повторный `--check --diff --limit spc` после сверки содержимого роли с эталоном — changed=0 по всем new-ролям (кроме check-only исключений с `ignore_errors`); обновить README/doc-комментарии в ролях при необходимости.

## 7. Рефакторинг: config-as-code (требования пользователя)

- [x] 7.1 Тема: `roles/hyprland/defaults/themes/github-dark.yaml` (colors/fonts/cursor/gtk/qt/icons/wallpaper/terminal) по палитре github-dark; `hyprland.theme` в defaults роли; загрузка `include_vars` первой задачей в ролях `wayland` и `hyprland` + assert существования файла темы; проверить выбор имени через host_vars.
- [x] 7.2 `host_vars/spc/wayland.yaml`: `wayland.monitors` в формате xorg.yaml (DP-3 base; DP-2 left-of, DP-1 right-of, transform 3/1; HDMI-A-1 above center; mode width/height/rate; vrr) и `wallpapers_dir`; удалить `*_note` из всех yaml change (host_vars/spc/{hyprland,pipewire,ly,wayland}.yaml).
- [x] 7.3 `roles/hyprland/tasks/monitors_facts.yaml`: итеративное разрешение `base/left-of/right-of/above|below` с выравниванием (низ/центр) и transform → факт позиций; юнит-проверка рендера против эталонных координат spc (0x0, -1920x240, 3840x240, 960x-1080).
- [x] 7.4 Роль `kitty`: перенос kitty.conf (шаблон: шрифт/цвета темы после include) и git-clone kitty-themes из wayland; `required_binaries: [kitty]`;wayland: убрать kitty и его git-задачу.
- [x] 7.5 Роль `flameshot`: шаблоны `flameshot.ini` (savePath/шорткаты/цвета темы) и `hypr/flameshot.lua` (bind, координаты pin-правила из переменной); удалить `flameshot.lua` и related из hyprland files.
- [x] 7.6 Темплейты hyprland: `binds.lua` (именованные `hyprland.keybindings.<имя>`, action в шаблоне), `autostart.lua` (списки run/start), `workspaces.lua` + waybar `hyprland.workspaces.json` (единый `hyprland.workspaces` + outputs из wayland.monitors), `hyprland.lua` (рамки/blur — тема), `x11.lua` (danger-рамки), `cursor.lua` (тема), `windows-rules.lua` (переменные ws/цвета), waybar `main.json` (outputs/height), css-waybar (палитра темы), `dunst/main.conf` (monitor по имени, цвета/шрифт/иконки темы), `jgmenu/main.conf`, `hyprqt6engine.conf`, `hyprpaper.conf` + `scripts/*.sh` (wallpapers_dir); clock.json календарь — цвета темы.
- [x] 7.7 host_vars/spc/hyprland.yaml: `theme`, терминал, dunst.monitor по имени, хост-специфичное; дефолты именованных keybindings/autostart/window_rules — в defaults роли; `globals_order` и `monitors` удалить.
- [x] 7.8 Playbook: добавить `kitty` (после wayland) и `flameshot` (после hyprland) с условием `workstations_wayland`; `--syntax-check`.
- [x] 7.9 Полный `--check` прогон на spc: failed=0, changed=0 по ролям wayland-стека (playerctl установлен на хост)
- [x] 7.10 `openspec validate add-wayland-roles --strict`; отметить пункты; обновить README-комментарии ролей при необходимости.

## Workflow follow-up

- Реальный деплой на spc по Migration Plan из design.md — только по явной команде пользователя, вне рамок change.
- Архивирование change после принятия.
