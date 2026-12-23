# kitty Specification

## Purpose

Определяет конфигурацию терминала kitty на Wayland-workstation ролью `kitty`, выделенной из роли `wayland`: деплой `~/.config/kitty` с цветами/шрифтом из темы оформления и тему kitty-themes из git, с read-only проверкой пакета из пакетного манифеста роли.

## Requirements

### Requirement: Проверка наличия kitty
Роль `kitty` НЕ устанавливает пакеты; она SHALL read-only проверять (в т.ч. в check-режиме) пакет `x11-terms/kitty` из манифеста `packages` defaults роли модуём `portage_state` (spec `system/package-manifest`) и падать drift-отчётом до деплоя файлов, если пакет отсутствует или не совпадает с манифестом. Установка/починка — через mcp-gentoo с разрешения оператора.

#### Scenario: kitty не установлен
- **WHEN** пакет `x11-terms/kitty` отсутствует на хосте
- **THEN** роль завершается ошибкой до деплоя файлов, ничего не устанавливается

#### Scenario: Расхождение с манифестом
- **WHEN** установленный пакет `x11-terms/kitty` не совпадает с записью манифеста (state/USE/keyword)
- **THEN** роль завершается ошибкой с drift-отчётом до деплоя файлов

### Requirement: Конфигурация kitty из темы
Роль `kitty` SHALL деплоить каждому не-root пользователю из `users` `~/.config/kitty/kitty.conf` шаблоном: шрифт и размер — из `desktop_theme.fonts.terminal`, подключение темы — из `desktop_theme.terminal.theme_include`, после include — переопределение `background`/`foreground`/`cursor` цветами темы; а также клонировать репозиторий kitty-themes в `~/.config/kitty/kitty-themes` (git-задача с `ignore_errors: "{{ ansible_check_mode }}"`).

#### Scenario: Конфиг с цветами темы
- **WHEN** роль `kitty` применена к spc при теме github-dark
- **THEN** `kitty.conf` подключает тему из kitty-themes и переопределяет фон/текст/курсор значениями темы, файл принадлежит пользователю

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
