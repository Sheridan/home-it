# flameshot Specification

## Purpose

Определяет конфигурацию скриншотера flameshot ролью `flameshot`, выделенной из дерева hyprland: пользовательский `flameshot.ini` (цвета из темы, пути и шорткаты из переменных) и интеграцию с Hyprland (модуль `flameshot.lua` с правилами окон и bind из переменных).

## Requirements

### Requirement: Проверка наличия flameshot
Роль `flameshot` НЕ устанавливает пакеты; она SHALL read-only проверять (в т.ч. в check-режиме) наличие бинарника `flameshot` из `merged_vars.flameshot.required_binaries` и падать со списком отсутствующего.

#### Scenario: flameshot не установлен
- **WHEN** бинарник `flameshot` отсутствует на хосте
- **THEN** роль завершается ошибкой до деплоя файлов, ничего не устанавливается

### Requirement: Конфигурация flameshot из переменных
Роль `flameshot` SHALL деплоить каждому не-root пользователю из `users`:
`~/.config/flameshot/flameshot.ini` шаблоном, где `savePath` строится из домашнего каталога и переменной каталога скриншотов, цвета интерфейса — из темы (accent/danger), словарь `[Shortcuts]` и прочие значения — из переменных роли (дефолт = эталонный spc);
и `~/.config/hypr/flameshot.lua` — bind клавиши запуска, правила float/pin с координатами из переменной.

#### Scenario: Скриншоты и hotkey из переменных
- **WHEN** роль `flameshot` применена к spc
- **THEN** `flameshot.ini` сохраняет снимки в `~/Pictures/screenshots` (из переменной) с цветами темы, а `flameshot.lua` биндит Print на `flameshot gui` без хардкода координат в `files/`
