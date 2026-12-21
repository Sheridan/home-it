# Proposal

## Why

Шесть wayland-ролей (`ly`, `kitty`, `pipewire`, `wayland`, `flameshot`, `hyprland`)
остались в модели «пакеты устанавливает пользователь»: их check.yaml ищут бинарники
через `command -v` и пути через `stat`, а переменные `required_binaries`/`required_paths`
разбросаны по defaults, `group_vars/all` и `host_vars/spc`. Меж тем change
`package-manifest` уже построил замену — read-only модуль `portage_state`, переиспользуемая
check-задача `portage/check_packages` и трёхслойный манифест (мигрировано ~30 ролей), — а
установка пакетов на Gentoo автоматизирована через mcp-gentoo (LLM). Старая модель
дублирует манифест, не видит vdb (USE/keyword) и закреплена в спеках, которые теперь
противоречат и коду, и спеке `system/package-manifest`.

## What Changes

- Шесть wayland-ролей получают голый ключ `packages` в defaults — манифест зависимостей
  роли в формате `system/package-manifest`; атомы и флаги `unstable` сверены с vdb spc
  (read-only, mcp-gentoo): `x11-misc/ly`, `x11-terms/kitty`, `media-video/pipewire`,
  `media-video/wireplumber`, `media-sound/alsa-utils`, `media-sound/easyeffects`,
  `sys-apps/xdg-desktop-portal`, `sys-apps/xdg-desktop-portal-gtk`,
  `gui-libs/xdg-desktop-portal-hyprland`, `gui-wm/hyprland`, `gui-apps/{uwsm,hyprpaper,
  hyprshade,hyprpicker,waybar,wl-clipboard}`, `x11-misc/{dunst,jgmenu}`,
  `net-wireless/blueman`, `net-im/telegram-desktop-bin`, `sys-apps/{openrazer,polychromatic}`,
  `media-sound/playerctl` (+ у `flameshot` и `hyprland` манифест уже есть — дополняется).
- Проверка «пакет установлен» подключается существующим механизмом:
  `set_fact packages_to_check` + `include_role: portage, tasks_from: check_packages`
  (паттерн уже мигрированных ролей; тег `packages`). У `hyprland` условная проверка
  `hyprland-plugin/hy3` (`when: hyprland.hy3.enabled`) сохраняется.
- **BREAKING** (для переменных, не для хостов): удаляются устаревшие проверки и переменные:
  блоки `command -v`/`stat`/assert из шести check.yaml, `required_binaries`/`required_paths`
  из defaults пяти ролей, `group_vars/all/hyprland.yaml` и `host_vars/spc/{hyprland,ly,
  pipewire,wayland}.yaml`, комментарии «пакеты устанавливает пользователь»; заголовок
  «Устанавливаем необходимые пакеты» в `roles/flameshot/tasks/main.yaml` заменяется на
  «Проверяем необходимые пакеты» (задача давно check-only).
- Правится тест-страж `tests/test_vars_layout.py`: из обязательных ключей host-деревьев
  ly/wayland/pipewire уходят `required_binaries`/`required_paths`.
- Спеки шести workstation-возможностей переводятся с модели «бинарники/пользователь» на
  «пакетный манифест роли»; устаревшее требование `workstation/hyprland` «Системная
  установка пакета плагина hy3» переписывается в «проверка пакета» (роль пакет не
  устанавливает — spec `system/package-manifest`).
- Дублирование осознанно (цена — одна лишняя vdb-сверка на прогон): `app-misc/jq`
  (`unstable: true`) входит в манифест `hyprland` — он был в её чек-листе, а групповая
  запись `group_packages` (`group_vars/gentoo.yaml`) продолжает покрывать группу;
  `media-video/wireplumber` входит в манифесты `pipewire` и `hyprland` (wpctl
  используется keybinding'ами hyprland — самодостаточность роли).

## Capabilities

### New Capabilities

(нет — механизм проверки пакетов уже описан в `system/package-manifest`; change
миграционный)

### Modified Capabilities

- `workstation/ly`: проверка наличия пакета — через манифест `packages` роли
  (`portage_state`, атом `x11-misc/ly`) вместо `command -v` бинарника.
- `workstation/kitty`: то же для атома `x11-terms/kitty` вместо переменной
  `kitty.required_binaries`.
- `workstation/pipewire`: проверка аудиостока — манифест роли (`media-video/pipewire`,
  `media-video/wireplumber`, `media-sound/alsa-utils`, `media-sound/easyeffects`)
  вместо списка бинарников из переменных.
- `workstation/wayland`: «проверка готовности сессии» — манифест роли
  (`sys-apps/xdg-desktop-portal`, `sys-apps/xdg-desktop-portal-gtk`,
  `gui-libs/xdg-desktop-portal-hyprland`) вместо `required_paths`; требование про
  gtk.portal переформулировано на уровень пакета.
- `workstation/flameshot`: проверка — существующий манифест `media-gfx/flameshot`
  (спека давно отстала от кода: роль уже проверяет пакет, а не бинарник).
- `workstation/hyprland`: «проверка композитора и окружения» — манифест роли вместо
  списка бинарников; требование «Системная установка пакета плагина hy3» → проверка
  пакета через `portage_state` (установка — вне Ansible); clipboard-sync: `wl-clipboard`
  в манифесте вместо `required_binaries`.

## Impact

- Код: `roles/{ly,kitty,pipewire,wayland,flameshot,hyprland}/tasks/*` (check.yaml,
  main.yaml, у flameshot — `tasks/Gentoo/packages.yaml` уже есть), defaults пяти ролей,
  `group_vars/all/hyprland.yaml`, `host_vars/spc/{hyprland,ly,pipewire,wayland}.yaml`.
- Тесты: `tests/test_vars_layout.py` (CONCERNS); `tests/test_package_manifest.py`
  должен остаться зелёным на новые записи (формат манифеста).
- Спеки: шесть файлов `openspec/specs/workstation/*/spec.md` (дельты в этом change).
- Хосты: верификация только read-only (`--check --limit spc --tags <роль>`, ad-hoc
  `portage_state`); установка/починка пакетов — вне этого change (mcp-gentoo,
  с разрешения оператора). Плейбуки (`deploy-linux-workstations.yaml`, `play.yaml`)
  не меняются. Секреты не затрагиваются.