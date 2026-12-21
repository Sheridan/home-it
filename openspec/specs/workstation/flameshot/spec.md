# flameshot Specification

## Purpose

Определяет конфигурацию скриншотера flameshot ролью `flameshot`, выделенной из дерева hyprland: read-only проверку пакета из пакетного манифеста роли, пользовательский `flameshot.ini` (цвета из темы, пути и шорткаты из переменных) и интеграцию с Hyprland (модуль `flameshot.lua` с правилами окон и bind из переменных).

## Requirements

### Requirement: Проверка наличия flameshot
Роль `flameshot` НЕ устанавливает пакеты; она SHALL read-only проверять (в т.ч. в check-режиме) наличие бинарника `flameshot` из ролевой переменной `flameshot.required_binaries` и падать со списком отсутствующего.

#### Scenario: flameshot не установлен
- **WHEN** бинарник `flameshot` отсутствует на хосте
- **THEN** роль завершается ошибкой до деплоя файлов, ничего не устанавливается

### Requirement: Конфигурация flameshot из переменных
Роль `flameshot` SHALL деплоить каждому не-root пользователю из `users` `~/.config/flameshot/flameshot.ini` шаблоном (пути и цвета из темы, `[Shortcuts]` из переменных; только ключи, поддерживаемые установленной версией — без удалённых вроде `useGrimAdapter`) и `~/.config/hypr/flameshot.lua`: bind запуска вызывает `flameshot screen --number <активный монитор> --edit`, window-правила — upstream-набор (float/pin без декораций, окно редактора в (0,0) активного монитора). Прежняя «парковка» окна в отрицательные координаты X11-эпохи недопустима: оверлей flameshot должен занимать весь активный экран.

#### Scenario: Скриншоты и hotkey из переменных
- **WHEN** роль `flameshot` применена к spc
- **THEN** `flameshot.ini` сохраняет снимки в `~/Pictures/screenshots` (из переменной) с цветами темы, а `flameshot.lua` биндит Print на захват активного монитора с редактором без хардкода координат «парковки» в `files/`

#### Scenario: Запуск без диалога ошибок конфигурации
- **WHEN** роль `flameshot` применена к хосту с установленной flameshot v14+ и после этого запущен flameshot
- **THEN** окно «You must resolve all errors before continuing» не появляется, `flameshot.ini` не содержит ключа `useGrimAdapter`

#### Scenario: Оверлей захвата на весь экран
- **WHEN** после деплоя роли и перезапуска конфигов Hyprland пользователь нажимает Print на рабочем столе
- **THEN** экран затемняется оверлеем flameshot на весь экран с панелью инструментов в пределах видимой области (окно не уведено правилом за край экрана)
