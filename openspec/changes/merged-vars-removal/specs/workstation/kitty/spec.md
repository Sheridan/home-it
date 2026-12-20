# workstation/kitty Spec Delta

## MODIFIED Requirements

### Requirement: Проверка наличия kitty
Роль `kitty` НЕ устанавливает пакеты; она SHALL read-only проверять (в т.ч. в check-режиме) наличие бинарника `kitty` из ролевой переменной `kitty.required_binaries` и падать со списком отсутствующего.

#### Scenario: kitty не установлен
- **WHEN** бинарник `kitty` отсутствует на хосте
- **THEN** роль завершается ошибкой до деплоя файлов, ничего не устанавливается