# Proposal

## Why

Позиция терминала автостарта задаётся двумя независимыми переменными (`terminal_autostart.workspace: 14` и `terminal_autostart.monitor: left`), которые рассинхронизированы: id 14 принадлежит монитору `top`. Шаблон `windows-rules.lua.j2` рендерит `hl.workspace_rule({ workspace = "14", monitor = "DP-2" })`, который загружается после `workspaces.lua` и перезаписывает привязку 14 → HDMI-A-1. В живой сессии воркспейс 14 физически живёт на DP-2: waybar показывает на левом баре пятую кнопку, а кнопка «14» верхнего бара переключает на левый монитор.

## What Changes

- В `windows-rules.lua.j2` выход монитора для терминала автостарта выводится из карты `hyprland.workspaces` обратным поиском (в каком мониторе живёт указанный id), а не берётся из отдельной переменной — рассинхрон становится невозможен по построению.
- **BREAKING** переменная `hyprland.terminal_autostart.monitor` удаляется из defaults и больше не читается; единственный источник привязки воркспейсов к мониторам — `hyprland.workspaces` (как уже требует спека «Раскладка мониторов…»).
- В `check.yaml` роли — проверка до деплоя: `terminal_autostart.workspace` и каждый id из `app_workspaces` должны присутствовать в `hyprland.workspaces`; иначе ошибка до изменения файлов на хосте (по образцу существующей проверки ключа монитора dunst).
- Следствие поведения: автостарт-терминал при `workspace: 14` стартует на верхнем мониторе (HDMI-A-1), а не на левом; размещение меняется значением `workspace`, а не отдельной переменной.

## Capabilities

### New Capabilities

(нет)

### Modified Capabilities

- `workstation/hyprland`: требование «Поэтапный автостарт сессии» — терминал автостарта размещается на воркспейсе из `hyprland.workspaces` (монитор выводится из карты, не настраивается отдельно); новый сценарий: unknown workspace id → ошибка до деплоя.

## Impact

- `roles/hyprland/templates/home/hypr/windows-rules.lua.j2` — вывод монитора из `hyprland.workspaces`.
- `roles/hyprland/defaults/main.yaml` — удаление ключа `terminal_autostart.monitor`.
- `roles/hyprland/tasks/check.yaml` — assert присутствия workspace-id в `hyprland.workspaces`.
- `host_vars/spc/hyprland.yaml` — переопределения `terminal_autostart` нет, правки не требуются.
- Живая сессия spc: после применения правила уже открытое окно kitty с ws14@DP-2 само не переезжает — требуется перезаход в сессию или ручной перенос (вне роли).
