# Proposal

## Why

В Hyprland нет удобной grouping-раскладки: окна нельзя объединять в деревья сплитов и вкладки, как в i3/sway. Плагин [hy3](https://github.com/outfoxxed/hy3) это умеет (i3-like tiling, вкладочные группы, autotile), и в роли уже лежит его черновик `files/home/hypr/layout.hy3.lua`, но он не подключён (`dofile` закомментирован в `hyprland.lua.j2:50`, `general.layout = "dwindle"`), а сам черновик нарушает конвенции роли: цвета и шрифты захардкожены в статичном файле, бинды не из переменных, плагин никак не проверяется/не ставится.

## What Changes

- Роль `hyprland` включает поддержку плагина hy3: per-user установка и включение через `hyprpm` (`hyprpm add` + `hyprpm enable`, идемпотентно; сборка происходит при `hyprpm reload -n`, уже присутствующем в автозапуске). Это осознанное исключение из правила «роли ничего не устанавливают»: hyprpm-плагин — не системный пакет, он живёт в `~/.local/share/hyprpm/<plugin>` пользователя; пакеты тулчейна сборки (git, cmake, g++, pkg-config) и заголовки hyprland по-прежнему ставит пользователь, и они добавляются в read-only проверку роли.
- Конфигурация hy3 становится шаблоном `templates/home/hypr/layout.hy3.lua.j2` вместо статичного `files/home/hypr/layout.hy3.lua`: палитра вкладок и шрифт — из темы оформления, геометрия вкладок/autotile — из переменных роли, все клавиши — из `hyprland.keybindings`.
- `hyprland.lua.j2`: условный `dofile("layout.hy3.lua")` и `general.layout = "hy3"` при включённом hy3 (иначе — dwindle, как сейчас).
- Набор биндов hy3: из черновика (создание групп h/v/tab, смена направления группы, фокус raise/lower, lock tab, expand/base) плюс навигация (перемещение фокуса по дереву hy3, переключение вкладок влево/вправо).
- Все включается/выключается переменной `hyprland.hy3.enabled` (по умолчанию включена).

## Capabilities

### New Capabilities

(нет)

### Modified Capabilities

- `workstation/hyprland`: требование «Проверка композитора и окружения» меняется — роль по-прежнему не ставит системные пакеты, но SHALL сама ставить/включать hyprpm-плагин hy3 per-user и проверять наличие тулчейна сборки hy3; добавляется новое требование «Плагины Hyprland: установка и конфигурация hy3» (per-user установка через hyprpm, layout из hy3, конфигурация плагина и бинды из темы и переменных).

## Impact

- `roles/hyprland/`: `defaults/main.yaml` (новая ветка `hyprland.hy3`, новые ключи `keybindings`, binarники проверки), `tasks/check.yaml`, новый `tasks/hy3_part.yaml` (или аналог) в `user_part.yaml`, `templates/home/hypr/hyprland.lua.j2`, новый `templates/home/hypr/layout.hy3.lua.j2`, удаление `files/home/hypr/layout.hy3.lua`.
- Хосты: при первом применении на spc — git-клон и сборка hy3 через hyprpm (время компиляции на хосте, ~первый запуск сессии); требуется установленный тулчейн сборки и hyprland-заголовки (пакеты пользователя, версии hy3/hyprland должны совпадать по тегам).
- Конфликтующих биндов с текущим `binds.lua` нет (SUPER+D/S/Z/A/X/E/R свободны; навигация берёт SUPER+стрелки и SUPER+comma/period).
- Внешние зависимости: hyprland 0.55+ (Lua-конфиг, `hl.plugin.hy3`), репозиторий outfoxxed/hy3.
