# Proposal

## Why

Роль `hyprland` собирает плагин hy3 per-user через `hyprpm add`, но не пересобирает его при апгрейде Hyprland: после обновления Hyprland 0.56 → 0.57.2 на spc старый `hy3.so` из hyprpm-кэша перестал загружаться (`undefined symbol: IPassElement::discard`), и tiling-лайаут молча деградировал. В hyproverlay появился пакет `hyprland-plugin/hy3`, который hyprpm-eclass собирает под установленную версию Hyprland и ставит system-wide в `/usr/lib/hyprland-plugins/libhy3.so` — это снимает с роли тулчейн-зависимости и per-user кэш.

## What Changes

- Роль `hyprland` при `hyprland.hy3.enabled` устанавливает пакет `hyprland-plugin/hy3` через существующий механизм `include_role: portage / tasks_from: install_package` (unstable, как `~amd64`-пакет) — вместо per-user `hyprpm add`/`hyprpm enable`.
- `hyprland.hy3.so_path` указывает на `/usr/lib/hyprland-plugins/libhy3.so` (именно `libhy3.so` — eclass сохраняет исходное имя файла); `hyprland.hy3.url` упраздняется.
- Удаляется `tasks/hy3_user.yaml` (hyprpm-реестр, `HYPRLAND_INSTANCE_SIGNATURE`-окружение) и проверка тулчейна сборки hyprpm (`git`/`cmake`/`g++`/`pkg-config`) из `tasks/check.yaml`.
- Проверка готовности при включённом hy3 проверяет наличие пакета/`.so` по `so_path`, а не тулчейн сборки.
- В README/комментариях роли фиксируется правило: после world-апгрейда, затронувшего Hyprland, пакет hy3 пересобирается (`emerge -1 hyprland-plugin/hy3`), поскольку эбилд не зависит от hyprland и portage не сделает это сам.
- hyprpm-кэш и реестр (`/var/cache/hyprpm/<user>/`) роль не трогает: разовая чистка `hyprpm remove hy3` выполнена вручную на spc.

## Capabilities

### New Capabilities

(нет)

### Modified Capabilities

- `workstation/hyprland`: требование о per-user установке hy3 через hyprpm заменяется требованием системной установки плагинового пакета через роль `portage`; требование проверки окружения теряет hyprpm-тулчейн и получает проверку пакета/`.so` при включённом hy3.

## Impact

- `roles/hyprland/`: `defaults/main.yaml`, `tasks/main.yaml`, `tasks/check.yaml`, удаление `tasks/hy3_user.yaml`, `README.md` роли.
- Шаблоны (`hyprland.lua.j2`, `layout.hy3.lua.j2`) не меняются — они читают `so_path` и переменные.
- Зависимость от наличия `hyproverlay` на хостах группы `workstations_wayland` (уже подключён на spc через `eselect-repository`/repos.conf).
- Никаких изменений в `host_vars/spc/hyprland.yaml` (hy3 там не переопределён), секретов и плейбуков.
