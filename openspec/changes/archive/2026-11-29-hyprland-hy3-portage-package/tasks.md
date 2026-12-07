# Tasks

## 1. Перевод hy3 на системный пакет

- [x] 1.1 В `roles/hyprland/defaults/main.yaml` в блоке `hy3`: удалить `url` и `required_binaries`, заменить `so_path` на статичный `/usr/lib/hyprland-plugins/libhy3.so`; обновить комментарии: пакет `hyprland-plugin/hy3` из hyproverlay собирается под установленную Hyprland, имя файла — `libhy3.so`; зафиксировать правило «после world-апгрейда с Hyprland пересобрать пакет: `emerge -1 hyprland-plugin/hy3`» (проверка: `yamllint`/`ansible-lint` не ругается, в файле нет `hyprpm`/`url`)
- [x] 1.2 В `roles/hyprland/tasks/main.yaml` добавить шаг установки пакета до `user_part`: `include_role {name: portage, tasks_from: install_package}` с `package: {name: hyprland-plugin/hy3, unstable: yes}` и `when: merged_vars.hyprland.hy3.enabled | bool` (проверка: `ansible-playbook deploy-linux-workstations.yaml --limit spc --tags hyprland --list-tasks` показывает задачу установки до деплоя в юзера)
- [x] 1.3 Проверить наличие `.so` на системном уровне: добавить в `tasks/main.yaml` после установки пакета `stat`+`assert` на `merged_vars.hyprland.hy3.so_path` при включённом hy3 с внятным `fail_msg` (проверка: при временно переопределённом `so_path` роль падает на assert до деплоя конфигов)
- [x] 1.4 Удалить per-user обвязку hy3: убрать из `roles/hyprland/tasks/user_part.yaml` шаги «Ставим hy3 через hyprpm», «Проверяем собранный hy3.so» и «hy3.so собран»; удалить файл `roles/hyprland/tasks/hy3_user.yaml` (проверка: `grep -rn "hy3_user\|hyprpm" roles/hyprland/` не находит ничего, кроме комментариев о миграции, если они решены оставить)
- [x] 1.5 В `roles/hyprland/tasks/check.yaml` убрать hy3-тулчейн: удалить set_fact `required_binaries_extra` (его единственный потребитель — hyprpm-тулчейн) и использовать только `merged_vars[ansible_role_name].required_binaries`; поправить комментарии про «пакеты ставит пользователь» с учётом исключения hy3 (проверка: `--list-tasks` по тегу hyprland не содержит задачи про дополнительный тулчейн, `cmake/g++/git/pkg-config` больше не требуются роли)

## 2. Проверка на spc

- [x] 2.1 Прогнать `ansible-playbook deploy-linux-workstations.yaml --limit spc --tags hyprland --check --diff` (только чтение): ожидается изменённый `~/.config/hypr/hyprland.lua` с `hl.plugin.load("/usr/lib/hyprland-plugins/libhy3.so")`, остальные файлы — без изменений, changed=0 по задаче установки пакета (пакет уже установлен)
- [x] 2.2 Применить роль точечно (`--limit spc --tags hyprland`, без `--check`) и проверить в новой сессии Hyprland: в `/var/log/hyprland/sheridan/<сессия>.log` нет `could not be loaded`/`undefined symbol`, `hyprctl clients`/фактический лайаут — hy3, вкладки и бинды `SUPER+d/s/z` работают; повторный прогон роли даёт changed=0

## Workflow follow-up

- После архивирования change — синк дельты в main-спеку `workstation/hyprland` (делает `openspec-archive-change`/`openspec-sync-specs`).
- Разовая чистка hyprpm-кэша на хостах группы уже выполнена вручную на spc (`hyprpm remove hy3`); для будущих хостов кэш hyprpm не создаётся, так как роль его больше не использует.
