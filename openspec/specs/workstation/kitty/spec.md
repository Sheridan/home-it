# kitty Specification

## Purpose

Определяет конфигурацию терминала kitty на Wayland-workstation ролью `kitty`, выделенной из роли `wayland`: деплой `~/.config/kitty` с цветами/шрифтом из темы оформления и тему kitty-themes из git, с проверкой наличия бинарника.

## Requirements

### Requirement: Проверка наличия kitty
Роль `kitty` НЕ устанавливает пакеты; она SHALL read-only проверять (в т.ч. в check-режиме) наличие бинарника `kitty` из `merged_vars.kitty.required_binaries` и падать со списком отсутствующего.

#### Scenario: kitty не установлен
- **WHEN** бинарник `kitty` отсутствует на хосте
- **THEN** роль завершается ошибкой до деплоя файлов, ничего не устанавливается

### Requirement: Конфигурация kitty из темы
Роль `kitty` SHALL деплоить каждому не-root пользователю из `users` `~/.config/kitty/kitty.conf` шаблоном: шрифт и размер — из `desktop_theme.fonts.terminal`, подключение темы — из `desktop_theme.terminal.theme_include`, после include — переопределение `background`/`foreground`/`cursor` цветами темы; а также клонировать репозиторий kitty-themes в `~/.config/kitty/kitty-themes` (git-задача с `ignore_errors: "{{ ansible_check_mode }}"`).

#### Scenario: Конфиг с цветами темы
- **WHEN** роль `kitty` применена к spc при теме github-dark
- **THEN** `kitty.conf` подключает тему из kitty-themes и переопределяет фон/текст/курсор значениями темы, файл принадлежит пользователю
