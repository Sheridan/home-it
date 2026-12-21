# Tasks

## 1. Шаблоны systemd user-юнитов

- [x] 1.1 `templates/home/systemd/user/hyprland-session.target.j2` (`StopWhenUnneeded=yes`)
- [x] 1.2 `templates/home/systemd/user/unit.service.j2` — общий шаблон для `waybar`/`dunst`/`hyprpaper` (деплой в `<имя>.service`): `PartOf/After/WantedBy=hyprland-session.target`, `Restart=always`, `RestartSec=2`, `RestartMaxDelaySec=30`, `RestartSteps=5`, `StartLimitIntervalSec=0`; `ExecStart`/описания — из новой переменной `hyprland.systemd_units`
- [x] 1.3 `defaults/main.yaml`: добавить `hyprland.systemd_units`; убрать waybar/dunst/hyprpaper из `hyprland.autostart.hyprland`

## 2. Tasks роли

- [x] 2.1 `tasks/user_part.yaml`: каталог `~/.config/systemd/user`, деплой 4 юнитов, `systemctl --user daemon-reload` + `enable` трёх сервисов (явные `XDG_RUNTIME_DIR`/`DBUS_SESSION_BUS_ADDRESS`), `restart hyprland-session.target` при изменении юнит-файлов
- [x] 2.2 Проверка бинарников (`check.yaml`/список):waybar/dunst/hyprpaper остаются в проверяемом списке через `systemd_units`

## 3. Shell-фазы автостарта

- [x] 3.1 `system-autostart.sh.j2`: `import-environment WAYLAND_DISPLAY HYPRLAND_INSTANCE_SIGNATURE XDG_CURRENT_DESKTOP`, `systemctl --user restart hyprland-session.target`, очистка `$XDG_RUNTIME_DIR/hypr/*` c guard'ом HIS
- [x] 3.2 `hyprland-autostart.sh.j2`: убрать `retry`-комментарий про waybar; формы `if pgrep …; then :; else cmd & fi` и `exec` в delay-ветке (D5)
- [x] 3.3 `user-autostart.sh.j2`: гейт 20 c → 10 c; guard-форма без осиротевших обёрток (D5)
- [x] 3.4 `autostart.lua.j2`: обновить комментарий про гейт/фазы

## 4. Проверка и деплой

- [x] 4.1 `ansible-playbook deploy-linux-workstations.yaml --limit spc --tags hyprland --check --diff` — чистый render всех шаблонов
- [x] 4.2 Деплой `--limit spc --tags hyprland`; на spc: три юнита enabled/active, бар/dunst/hyprpaper в `systemctl --user`, краш-waybar перезапускается (`kill` → появился снова)
- [x] 4.3 Повторный прогон роли: changed=0, живая сессия не дёргается
- [x] 4.4 `python3 -m unittest discover -s tests`

## 5. Совместимость ротации обоев с hyprpaper 0.8.x (hyprwire IPC)

- [x] 5.1 `wallpaper-change.sh.j2`: убрать `preload`/`unload`/трекер `/tmp/hyprland.<mon>.wp` (в hyprwire-IPC их нет), оставить `hyprctl hyprpaper wallpaper <mon>,<file>,cover`
- [x] 5.2 Деплой `--limit spc --tags hyprland`: скрипт отрабатывает без ошибок, обои монитора меняются (`listactive` до/после), повторный прогон changed=0
