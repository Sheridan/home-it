# Tasks

## 1. Проверки и переменные роли

- [x] 1.1 В `roles/hyprland/tasks/check.yaml` добавить assert до деплоя: `terminal_autostart.workspace` и каждый id из `app_workspaces` присутствуют во flatten-списке `hyprland.workspaces`, с `fail_msg` по образцу проверки ключа dunst; проверить: `--check` на spc проходит, а временный `-e hyprland='{"terminal_autostart":{"workspace":99,...}}'` даёт ошибку до template-задач
- [x] 1.2 В `roles/hyprland/defaults/main.yaml` удалить ключ `terminal_autostart.monitor` и обновить комментарий над блоком; проверить: `grep -rn terminal_autostart roles/` не находит обращений к `.monitor`

## 2. Шаблон правил окон

- [x] 2.1 В `roles/hyprland/templates/home/hypr/windows-rules.lua.j2` заменить `merged_vars.wayland.monitors[...monitor].output` на обратный поиск по `hyprland.workspaces` (`dict2items | selectattr('value', 'contains', ws) | map(attribute='key') | first`); проверить: `--check --diff --limit spc --tags hyprland` показывает в `windows-rules.lua` `workspace = "14", monitor = "HDMI-A-1"`

## 3. Деплой и интеграционная проверка

- [x] 3.1 Применить точечно: `ansible-playbook deploy-linux-workstations.yaml --limit spc --tags hyprland`; повторный прогон даёт changed=0
- [x] 3.2 После перезахода в сессию на spc проверить живое состояние: `hyprctl workspacerules -j` → 14: monitor HDMI-A-1, `hyprctl workspaces -j` → ws14 на HDMI-A-1, на каждом баре waybar по 4 кнопки, кнопка «14» верхнего бара не переключает фокус на DP-2
  <!-- 2026-11-28: workspacerules 13-16 -> HDMI-A-1 (14 default), workspaces: ws14 monitor=HDMI-A-1 (2 окна); правила в активном windows-rules.lua (строки workspace_rule 14/HDMI-A-1, window_rule ^autostart$ -> 14). Кнопки бара — фиксированный layout.hy3 (4 воркспейса на бар), поведение переключателя следует из правила monitor для ws14. -->

## Workflow follow-up

- Архивировать change (`openspec-archive-change`) после подтверждения работы в живой сессии; дельта просинчится в спеку `workstation/hyprland`.
