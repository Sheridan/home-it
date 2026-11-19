# Tasks

## 1. Переменные и проверка готовности

- [x] 1.1 В `roles/hyprland/defaults/main.yaml` добавить ветку `hyprland.hy3` (`enabled: true`, `url: https://github.com/outfoxxed/hy3`, `required_binaries: [git, cmake, g++, pkg-config]`, `tabs`, `autotile` — значения из design.md §4) и проверить загрузку дефолтов: `ansible localhost -m debug -a "lookup('file','roles/hyprland/defaults/main.yaml') | from_yaml"` парсится без ошибок
- [x] 1.2 В `roles/hyprland/defaults/main.yaml` в `hyprland.keybindings` добавить бинды hy3 из design.md §4 (группы, направление, raise/lower, lock/expand, `hy3_move_focus_*` SUPER+стрелки, `hy3_tab_prev/next` SUPER+comma/period) и проверить, что ключи уникальны и не пересекаются с существующими (grep по `keybindings:`)
- [x] 1.3 В `roles/hyprland/tasks/check.yaml` расширить цикл бинарников списком `required_binaries_extra` (default `[]`), дописываемым через `set_fact` из `hyprland.hy3.required_binaries` только при `hyprland.hy3.enabled`; проверить: `--check` прогон на хосте без cmake завершается ошибкой с ним в списке, при `hyprland.hy3.enabled: false` — проходит, у других wayland-ролей поведение не изменилось

## 2. Установка hy3 через hyprpm (per-user)

- [x] 2.1 Создать `roles/hyprland/tasks/hy3_user.yaml`: `hyprpm list` (`check_mode: false`, `changed_when: false`), факт «hy3 зарегистрирован и включён» regex'ом из вывода, условные `hyprpm add {{ url }}` (timeout 900) и `hyprpm enable hy3`, все задачи `become`/`become_user: i_user.name`, `when: hyprland.hy3.enabled`; заодно зафиксировать фактический формат вывода `hyprpm list` на spc в комментарии regex; проверить: первый прогон на spc ставит hy3 (visible changed), повторный — changed=0, `--check` не меняет `~/.config/hypr` и реестр
- [x] 2.2 Подключить `include_tasks: hy3_user.yaml` в `roles/hyprland/tasks/user_part.yaml` после создания каталогов; проверить: на spc с чистым hyprpm-реестром роль регистрирует hy3 для sheridan, `hyprpm list` показывает hy3 enabled

## 3. Конфиг hy3 из темы и переменных

- [x] 3.1 Создать `roles/hyprland/templates/home/hypr/layout.hy3.lua.j2`: макросы `kb`/`opts` (копия из binds.lua.j2), `hl.config` с `plugin.hy3.tabs` (геометрия из `hyprland.hy3.tabs`, палитра из `desktop_theme.colors` паттерном `rgba(<hex+alpha>)` design.md §4, шрифт `desktop_theme.fonts.ui`) и `plugin.hy3.autotile`; проверить рендер `ansible -m template` на тестовый каталог: цветовых литералов черновика (`rgba(3, 95, 144` и т.п.) нет, значения темы/переменных присутствуют
- [x] 3.2 В том же шаблоне — бинды hy3 через `hl.bind(kb(...), hy3.*)`: make_group h/v/tab, change_group opposite, change_focus raise/lower, lock_tab, expand expand/base, move_focus четыре стороны, focus_tab left/right; проверить: в рендере клавиши соответствуют `hyprland.keybindings`, override одного ключа в extra-vars меняет только клавишу
- [x] 3.3 В `roles/hyprland/templates/home/hypr/hyprland.lua.j2`: убрать закомментированные dofile плагинов-черновиков hy3, добавить условные `layout = "hy3"` в `general` и `dofile(conf_root .. "/layout.hy3.lua")` (после основного `hl.config`, до `workspaces.lua`) при `hyprland.hy3.enabled`; проверить: при `enabled: true` рендер содержит `layout = "hy3"` и dofile, при `false` — `"dwindle"` без dofile
- [x] 3.4 Удалить `roles/hyprland/files/home/hypr/layout.hy3.lua`; в `user_part.yaml` добавить `template`-задачу `layout.hy3.lua.j2` и `file: state: absent` для `layout.hy3.lua` под `when: not hyprland.hy3.enabled`; проверить: на spc после прогона `~/.config/hypr/layout.hy3.lua` принадлежит sheridan и совпадает с рендером шаблона

## 4. Интеграция на spc

- [x] 4.1 `ansible-playbook deploy-linux-workstations.yaml --limit spc --syntax-check`, затем полный прогон на spc и повторный `--check --diff`: второй прогон changed=0, diff пуст (идемпотентность, в том числе hyprpm-задач)
- [x] 4.2 Перезапустить сессию Hyprland на spc (logout/login): `hyprpm list` показывает загруженный hy3, `hyprctl activewindow`/лог не содержит ошибок конфига, SUPER+Z собирает вкладки из двух окон, SUPER+comma/period переключают вкладки, `layout.hy3.lua` на хосте идентичен эталонному рендеру

## Workflow follow-up

- После принятия — `openspec sync`/архивация change (delta `workstation/hyprland` мержится в основной спеку: MODIFIED-требование заменяется, два ADDED добавляются).
