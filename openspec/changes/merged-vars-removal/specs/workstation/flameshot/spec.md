# workstation/flameshot Spec Delta

## MODIFIED Requirements

### Requirement: Проверка наличия flameshot
Роль `flameshot` НЕ устанавливает пакеты; она SHALL read-only проверять (в т.ч. в check-режиме) наличие бинарника `flameshot` из ролевой переменной `flameshot.required_binaries` и падать со списком отсутствующего.

#### Scenario: flameshot не установлен
- **WHEN** бинарник `flameshot` отсутствует на хосте
- **THEN** роль завершается ошибкой до деплоя файлов, ничего не устанавливается