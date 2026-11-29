# Proposal

## Why

Шаблон `roles/flameshot/templates/home/flameshot.ini.j2` пишет ключ `useGrimAdapter=true`, удалённый из Flameshot в v14 (после перехода на нативный wayland-скриншотинг, flameshot#4498). На установленной v15.0.0 любой запуск Flameshot показывает окно «You must resolve all errors before continuing: useGrimAdapter» с кнопками удаления ключа — то есть «всплывающее окно», которое пользователь воспринимал как неработающий Flameshot (битые шрифты окна починены отдельным change `fix-qt-font-theme`).

## What Changes

- Из шаблона `flameshot.ini.j2` удаляется строка `useGrimAdapter=true` — ключ более не поддерживается, а его наличие делает каждый запуск flameshot интерактивным диалогом об ошибке.
- Никаких других ключей шаблон не затрагивает: диалог ошибок на spc перечисляет только `useGrimAdapter`; граббер grim/nativный путь на v15 включён по умолчанию и настройке не подлежит.

Вне объёма: формат `buttons=@Variant(...)` (Qt5-сериализация, ошибки не вызывает), прочие устаревшие ключи, которых в шаблоне нет (`disabledGrimWarning`).

## Capabilities

### New Capabilities

(нет)

### Modified Capabilities

- `workstation/flameshot`: требование «Конфигурация flameshot из переменных» уточняется — деплоимый `flameshot.ini` SHALL не содержать ключей, не поддерживаемых установленной версией flameshot; добавляется сценарий запуска без диалога об ошибках конфигурации.

## Impact

- `roles/flameshot/templates/home/flameshot.ini.j2` (удаление одной строки).
- Деплой: роль `flameshot` точечно на хостах Wayland-стека; у пользователей перезапишется `~/.config/flameshot/flameshot.ini`.
