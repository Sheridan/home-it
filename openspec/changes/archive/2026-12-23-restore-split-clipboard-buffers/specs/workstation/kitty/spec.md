# Spec Delta

## ADDED Requirements

### Requirement: Выделение в kitty не засоряет буфер обмена
Роль `kitty` SHALL деплоить в `~/.config/kitty/kitty.conf` значение `copy_on_select no`: выделение текста мышкой в kitty не записывается в буфер обмена (CLIPBOARD) — буфер засоряется только явным копированием; выделение при этом остаётся доступным через PRIMARY-селекцию штатными средствами композитора. Требование «Вставка из буфера обмена по Shift+Insert и средней кнопке» при этом не изменяется: маппинги `shift+insert` и средней кнопки на `paste_from_clipboard` продолжают деплоиться.

#### Scenario: Конфиг содержит copy_on_select no
- **WHEN** роль `kitty` применена к хосту из группы `workstations_wayland`
- **THEN** развёрнутый `~/.config/kitty/kitty.conf` содержит строку `copy_on_select no`, не содержит `copy_on_select yes`, строки маппингов `map shift+insert paste_from_clipboard` и `mouse_map middle release ungrabbed paste_from_clipboard` остаются на месте, повторный прогон роли не меняет файл

#### Scenario: Выделение в kitty не перезаписывает буфер обмена
- **WHEN** пользователь скопировал текст A (Ctrl+C) в одном приложении, затем выделил мышкой другой текст B в kitty и нажал Ctrl+V в любом приложении
- **THEN** вставлен текст A — выделение B не попало в буфер обмена

#### Scenario: Копирование из kitty по-прежнему доступно
- **WHEN** пользователь выделил текст в kitty и скопировал его явным копированием (клавишами kitty)
- **THEN** текст доступен для вставки Ctrl+V в других приложениях сессии