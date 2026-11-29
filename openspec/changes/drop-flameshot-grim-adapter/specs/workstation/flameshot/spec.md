# Spec Delta

## MODIFIED Requirements

### Requirement: Конфигурация flameshot из переменных
Роль `flameshot` SHALL деплоить каждому не-root пользователю из `users`:
`~/.config/flameshot/flameshot.ini` шаблоном, где `savePath` строится из домашнего каталога и переменной каталога скриншотов, цвета интерфейса — из темы (accent/danger), словарь `[Shortcuts]` и прочие значения — из переменных роли (дефолт = эталонный spc);
и `~/.config/hypr/flameshot.lua` — bind клавиши запуска, правила float/pin с координатами из переменной.
Деплоимый `flameshot.ini` SHALL содержать только ключи, поддерживаемые установленной версией flameshot (шаблон не SHALL писать удалённые/устаревшие ключи вроде `useGrimAdapter`), чтобы запуск не требовал ручного «исправления ошибок конфигурации».

#### Scenario: Скриншоты и hotkey из переменных
- **WHEN** роль `flameshot` применена к spc
- **THEN** `flameshot.ini` сохраняет снимки в `~/Pictures/screenshots` (из переменной) с цветами темы, а `flameshot.lua` биндит Print на `flameshot gui` без хардкода координат в `files/`

#### Scenario: Запуск без диалога ошибок конфигурации
- **WHEN** роль `flameshot` применена к хосту с установленной flameshot v14+ и после этого запущен flameshot
- **THEN** окно «You must resolve all errors before continuing» не появляется, `flameshot.ini` не содержит ключа `useGrimAdapter`
