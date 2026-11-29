# Tasks

## 1. Сжать формат строк шрифтов Qt в теме

- [x] 1.1 В `roles/hyprland/defaults/themes/github-dark.yaml` заменить `qt.font_general` на `"Comfortaa,11,-1,5,400,0"` и `qt.font_fixed` на `"Ubuntu Mono,11,-1,5,400,0"`. Проверка: `grep -n 'font_general\|font_fixed' roles/hyprland/defaults/themes/github-dark.yaml` показывает строки из шести полей без хвоста `,1,Regular,0,0`; `yamllint`/чтение файла без ошибок.
- [x] 1.2 Прогнать роль точечно: `ansible-playbook deploy-linux-workstations.yaml --limit spc --tags wayland`. Проверка: tasks роли прошли без изменений у чужих ролей; `~/.config/qt6ct/qt6ct.conf` после прогона содержит `general="Comfortaa,11,-1,5,400,0"` и `fixed="Ubuntu Mono,11,-1,5,400,0"`.
- [x] 1.3 Повторный прогон той же команды в режиме `--check --diff` (`--limit spc --tags wayland`) даёт changed=0 и пустой diff по `qt6ct.conf`.

## 2. Визуальная верификация на Qt6-приложениях

- [x] 2.1 Запустить KeePassXC в текущей сессии и снять окно (`grim`): меню, заголовки и кнопки отрисованы Comfortaa, кириллица читаема, квадратов/битых глифов нет (сравнить с эталоном диагностики — диалог «Открыть базу KeepassXC»).
- [x] 2.2 Запустить Flameshot (Qt6-сборка): панель инструментов/подписи кнопок читаемы шрифтом темы.

## 3. Фиксация результата

- [x] 3.1 Обновить спеку `workstation/wayland` дельтой из этого change (sync при архивации) и закоммитить правку темы вместе с артефактами change. Проверка: в git-диффе только `github-dark.yaml` и каталог change; `python3 -m tests.test_secret_policy` проходит.
