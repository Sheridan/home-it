# workstation/kitty Spec Delta

## MODIFIED Requirements

### Requirement: Проверка наличия kitty
Роль `kitty` НЕ устанавливает пакеты; она SHALL read-only проверять (в т.ч. в check-режиме) пакет `x11-terms/kitty` из манифеста `packages` defaults роли модуём `portage_state` (spec `system/package-manifest`) и падать drift-отчётом до деплоя файлов, если пакет отсутствует или не совпадает с манифестом. Установка/починка — через mcp-gentoo с разрешения оператора.

#### Scenario: kitty не установлен
- **WHEN** пакет `x11-terms/kitty` отсутствует на хосте
- **THEN** роль завершается ошибкой до деплоя файлов, ничего не устанавливается

#### Scenario: Расхождение с манифестом
- **WHEN** установленный пакет `x11-terms/kitty` не совпадает с записью манифеста (state/USE/keyword)
- **THEN** роль завершается ошибкой с drift-отчётом до деплоя файлов