# Spec Delta

## ADDED Requirements

### Requirement: Доступность Screenshot-портала через Access-бэкенд
Роль `wayland` SHALL деплоить в пользовательский `portals.conf` явный выбор бэкенда `org.freedesktop.impl.portal.Access=gtk` и SHALL включать `/usr/share/xdg-desktop-portal/portals/gtk.portal` в read-only чеклист требований роли (пакет ставит пользователь). Без Access-бэкенда фронтенд порталов не экспортирует `org.freedesktop.portal.Screenshot`, и захват экрана через портал недоступен.

#### Scenario: Чеклист требует gtk-портал
- **WHEN** роль `wayland` выполняется на хосте без установленного файла `gtk.portal`
- **THEN** роль завершается ошибкой со списком отсутствующего, ни один файл конфигурации не изменён

#### Scenario: Print запускает захват через портал
- **WHEN** роль `wayland` применена к хосту, сессия перезапущена, и пользователь нажимает Print (запуск `flameshot gui`)
- **THEN** на шине присутствует интерфейс `org.freedesktop.portal.Screenshot`, Flameshot не печатает «Не существует интерфейса org.freedesktop.portal.Screenshot» и oверлей захвата появляется

### Requirement: Бесшовный выбор источника шаринга экрана
Роль `wayland` SHALL деплоить каждому не-root пользователю из `users` конфигурацию XDPH с автопикером источника шаринга и токеном запоминания, так чтобы запрос ScreenCast не показывал диалог «Select what to share». При явном window-режиме автопикер возвращает сфокусированное окно — возможность шарить конкретное окно сохраняется без системных диалогов.

#### Scenario: Jitsi-шаринг без диалога «Select what to share»
- **WHEN** роль применена, XDPH перезапущен, и веб-приложение в браузере запрашивает демонстрацию экрана
- **THEN** диалог выбора источника не появляется, шаринг сразу стартует с монитором из `wayland.portal.screencast.default_output` (пусто — первый монитор XDPH), повторные запросы проходят по запомненному токену

#### Scenario: Шаринг конкретного окна по запросу пользователя
- **WHEN** пользователь явно выбирает режим окна (режим `window`) и запускает шаринг
- **THEN** диалог XDPH не появляется, шарится сфокусированное в Hyprland окно, определённое автопикером по active-window

#### Scenario: Идемпотентность файлов шаринга
- **WHEN** роль `wayland` применяется повторно в `--check --diff` после деплоя
- **THEN** `xdph.conf` и скрипт автопикера не помечаются изменёнными, скрипт сохраняет флаг executable и владельца-пользователя

## MODIFIED Requirements

### Requirement: Конфиг порталов — единственная пользовательская копия
Роль `wayland` SHALL деплоить конфигурацию порталов в `~/.config/xdg-desktop-portal/portals.conf` пользователя (выбор hyprland по умолчанию, включая ScreenCast и Screenshot, и явный `Access=gtk` поверх fallback'а фронтенда) и НЕ SHALL создавать общесистемный `/etc/xdg/xdg-desktop-portal/portals.conf` — дубли недопустимы.

#### Scenario: Конфиг порталов на хосте
- **WHEN** роль `wayland` применена к хосту группы `workstations_wayland`
- **THEN** пользовательский `portals.conf` содержит `default=hyprland`, выбор hyprland для ScreenCast и Screenshot и строку `org.freedesktop.impl.portal.Access=gtk`, а задача роли не создаёт файл в `/etc/xdg`
