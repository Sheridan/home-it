# Spec Delta

## ADDED Requirements

### Requirement: Вставка из буфера обмена по Shift+Insert и средней кнопке
Роль `kitty` SHALL деплоить в `~/.config/kitty/kitty.conf` маппинги `map shift+insert paste_from_clipboard` и `mouse_map middle release ungrabbed paste_from_clipboard`, переопределяющие дефолтные маппинги kitty (`shift+insert` и средняя кнопка мыши — на `paste_from_selection`, PRIMARY selection): вставка по `Shift+Insert` и средней кнопкой мыши SHALL выполняться из буфера обмена (CLIPBOARD). Прочие дефолтные маппинги kitty (включая `ctrl+shift+v`) роль SHALL не изменять.

#### Scenario: Конфиг содержит маппинги вставки
- **WHEN** роль `kitty` применена к хосту из группы `workstations_wayland`
- **THEN** развёрнутый `~/.config/kitty/kitty.conf` содержит строки `map shift+insert paste_from_clipboard` и `mouse_map middle release ungrabbed paste_from_clipboard`, файл принадлежит пользователю, повторный прогон роли не меняет файл

#### Scenario: Shift+Insert вставляет буфер обмена
- **WHEN** пользователь скопировал текст (Ctrl+C) в любом приложении сессии, переключился в kitty и нажал `Shift+Insert`
- **THEN** в kitty вставлен текст из буфера обмена, а не ранее выделенное в kitty содержимое PRIMARY-селекции

#### Scenario: Средняя кнопка в kitty вставляет буфер обмена
- **WHEN** пользователь скопировал текст (Ctrl+C) в любом приложении сессии, переключился в kitty и нажал среднюю кнопку мыши
- **THEN** в kitty вставлен текст из буфера обмена (путь CLIPBOARD), а не устаревшее содержимое PRIMARY-селекции