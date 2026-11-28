# Spec Delta

## MODIFIED Requirements

### Requirement: Поэтапный автостарт сессии (system → hyprland → user)
Роль SHALL разделять автостарт `hyprland.autostart` на блоки `system`, `hyprland`, `user`, запускаемые при старте сессии в порядке зависимостей (демоны → приложения композитора → приложения трея по готовности StatusNotifierWatcher), без config-time блока `run`; терминальный экземпляр автостарта SHALL размещаться на воркспейсе из `hyprland.workspaces` без влияния на остальные экземпляры класса.

#### Scenario: Трейд-апплеты не теряют трей
- **WHEN** сессия запущена, waybar поднялся и зарегистрировал StatusNotifierWatcher
- **THEN** блок `user` стартован после регистрации воркера, и иконки его приложений присутствуют в трее waybar

#### Scenario: Тайм-аут ожидания воркера
- **WHEN** `org.kde.StatusNotifierWatcher` не появился в пределах тайм-аута
- **THEN** блок `user` запускается с guard'ами в любом случае, сессия остаётся рабочей

#### Scenario: Терминал автостарта на заданном мониторе
- **WHEN** автостарт запускает kitty с пометкой класса autostart
- **THEN** окно открывается на воркспейсе `terminal_autostart.workspace`, прибинженном к монитору, выведенному из `hyprland.workspaces`, правило в `windows-rules.lua` не переопределяет этот монитор, а kitty, запущенные пользователем вручную, ведут себя как прежде

#### Scenario: Дубли при перезагрузке конфига
- **WHEN** конфигурация Hyprland перезагружена (в т.ч. второй проход из-за загрузки плагина)
- **THEN** приложения автостарта не получают повторных экземпляров

## ADDED Requirements

### Requirement: Валидация id воркспейсов до деплоя
Роль SHALL до деплоя конфигурации проверять, что `terminal_autostart.workspace` и каждый id из `hyprland.app_workspaces` присутствуют в карте `hyprland.workspaces`; любой отсутствующий id SHALL приводить к ошибке роли до изменения файлов на хосте.

#### Scenario: Неизвестный id воркспейса
- **WHEN** `terminal_autostart.workspace` или значение из `app_workspaces` отсутствует в `hyprland.workspaces` хоста
- **THEN** роль завершается ошибкой до деплоя конфигов с указанием проблемного id

#### Scenario: Корректные id проходят проверку
- **WHEN** все workspace-id переменных роли присутствуют в `hyprland.workspaces`
- **THEN** проверка проходит без изменений, повторный прогон роли даёт changed=0
