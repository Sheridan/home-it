# Design

## Context

См. proposal.md — Why. Текущее состояние: `workspaces.lua.j2` рендерит по правилу `workspace_rule` на каждый id из `hyprland.workspaces` (id → выход монитора); `windows-rules.lua.j2` рендерит второе, независимое правило для `terminal_autostart.workspace` с monitor из отдельной переменной и грузится в `hyprland.lua.j2` позже (`hyprland.lua.j2:113-115`), поэтому при мерже правил Hyprland monitor из windows-rules побеждает. В `check.yaml` уже есть образец pre-deploy валидации с `fail_msg` (проверка ключа монитора dunst) — новый assert повторяет его форму.

## Goals / Non-Goals

**Goals:**
- Монитор терминала автостарта физически не может разойтись с картой `hyprland.workspaces`.
- Опечатка/несуществующий workspace-id в переменных роли падает до деплоя, а не проявляется в живой сессии.

**Non-Goals:**
- Переработка схемы `terminal_autostart` (кроме удаления ключа `monitor`).
- Правка waybar-конфига: `persistent-workspaces` уже рендерится из `hyprland.workspaces` и после фикса становится консистентным сам собой.
- Перенос уже открытого окна kitty в существующей сессии (операционный шаг, не роль).

## Decisions

1. **Монитор выводится из карты обратным поиском в шаблоне, а не удаляется вместе с правилом.** В `windows-rules.lua.j2` вместо `merged_vars.wayland.monitors[terminal_autostart.monitor].output` — поиск ключа монитора, в чьём списке id есть `terminal_autostart.workspace` (`dict2items | selectattr('value', 'contains', ws) | map(attribute='key') | first`), затем `wayland.monitors[<ключ>].output`. Альтернатива — вообще убрать `workspace_rule` из windows-rules как дубль правила из workspaces.lua — отклонена: сохраняем явную привязку автостарта в его собственном блоке, как задумано в исходном конфиге; идентичные monitor в двух правилах безвредны (мерж даёт тот же результат).
2. **`terminal_autostart.monitor` удаляется из defaults и из шаблона.** Единственный источник привязки — `hyprland.workspaces` (прямое следствие требования спеки «привязки воркспейсов к мониторам SHALL брать из единого источника»). Держать ключ «для совместимости» нельзя — сам его присутствие и есть источник рассинхрона.
3. **Assert в `check.yaml` валидирует все workspace-id переменных роли**: `terminal_autostart.workspace` и значения `app_workspaces` должны входить во flatten-список `hyprland.workspaces`. Альтернатива — полагаться на `| first` в шаблоне (рухнет посреди user_part без внятного сообщения) — отклонена по образцу dunst-проверки: падение до деплоя файлов. Проверка read-only, корректна в `--check`.

## Risks / Trade-offs

- Хост с урезанной картой `workspaces` и дефолтными `app_workspaces` (13/9/12) начнёт падать на assert → это и есть цель (явная ошибка вместо тихой потери правила); при необходимости хост переопределяет `app_workspaces` в host_vars.
- В уже запущенной сессии spc воркспейс 14 остаётся на DP-2 до перезахода: правило `workspace_rule` применяется при резолве воркспейса, существующее окно не «переезжает» по reload. Митигация — шаг миграции (перезаход в сессию).
- Jinja-тест `contains` работает со списками скалярных id; строковые id в переопределённой карте (`["14"]`) assert не пропустит (int != str) — допустимо: карта и так сравнивается с сам собой в workspaces.lua, mixed-types ловятся ошибкой до деплоя.

## Migration Plan

1. Применить роль точечно: `ansible-playbook deploy-linux-workstations.yaml --limit spc --tags hyprland`.
2. Перезаход в сессию Hyprland на spc (или `hyprctl reload` + ручной перенос окна автостарта).
3. Верификация: `hyprctl workspacerules -j` → 14: monitor HDMI-A-1; `hyprctl workspaces -j` → ws14 на HDMI-A-1; на каждом баре waybar по 4 кнопки, кнопка «14» верхнего бара не уводит фокус на DP-2.
4. Откат — revert коммита и повторное применение роли; состояние сессии откатывается перезаходом.
