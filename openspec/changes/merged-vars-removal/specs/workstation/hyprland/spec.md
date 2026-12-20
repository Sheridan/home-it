# workstation/hyprland Spec Delta

## MODIFIED Requirements

### Requirement: Тема оформления
Роль `hyprland` SHALL хранить темы в `roles/hyprland/defaults/themes/<имя>.yaml`, а в переменных хоста задавать только имя темы (`hyprland.theme`); роль SHALL загружать файл темы через `include_vars` (подкаталоги defaults не подхватываются механизмом Ansible по умолчанию) и использовать его поля во всех шаблонах конфига. Несуществующее имя темы SHALL приводить к ошибке до деплоя.

#### Scenario: Тема выбирается именем
- **WHEN** в `host_vars/spc/hyprland.yaml` указано `hyprland.theme: github-dark`
- **THEN** все деплойные конфиги содержат палитру/шрифты/курсор/иконки из `defaults/themes/github-dark.yaml` (поля `colors`/`fonts`/`cursor`/`gtk`/`qt`/`icons`/`wallpaper`/`terminal`) — рамки, waybar включая CSS, dunst, jgmenu, курсор, gsettings в автозапуске, hyprpaper — и в них нет цветов прежней зелёной палитры

#### Scenario: Несуществующая тема
- **WHEN** указано имя темы, файла которой нет
- **THEN** роль завершается ошибкой до изменения файлов на хосте

### Requirement: Раскладка мониторов из wayland.yaml с вычислением позиций
Роль `hyprland` SHALL генерировать `monitors.lua` из переменной `wayland.monitors` (host_vars, формат `xorg.yaml`), вычисляя абсолютные позиции из относительных и учитывая `transform` в логических размерах; scale/vrr/bitdepth/cm подставляются из описания. Привязки воркспейсов к мониторам SHALL брать из единого источника `hyprland.workspaces` (имя монитора → список id), используемого и `workspaces.lua`, и waybar `hyprland/workspaces`.

#### Scenario: Правила вычисления позиций
- **WHEN** монитор описан как `base`, `left-of`/`right-of` или `above`/`below` от другого монитора
- **THEN** base получает 0x0; left-of/right-of выравниваются по нижнему краю ссылочного; above/below центрируются по горизонтали; transform 1/3 меняют местами w/h; mode рендерится `widthxheight@rate`

#### Scenario: Мониторы spc из переменных
- **WHEN** конфигурация деплоится на spc
- **THEN** `monitors.lua` содержит DP-3 (3840x2160@60, 0x0, vrr), DP-2 и DP-1 (1920x1200@74.94 с transform 3/1, позиции left-of/right-of с выравниванием по нижнему краю), HDMI-A-1 (1920x1080@74.97, above по центру)

#### Scenario: Другой хост группы
- **WHEN** в группу `workstations_wayland` добавлен хост со своим `wayland.yaml`
- **THEN** конфиг мониторов и привязки воркспейсов генерируются из его переменных без изменения роли