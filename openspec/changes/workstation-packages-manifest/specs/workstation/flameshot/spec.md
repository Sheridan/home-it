# workstation/flameshot Spec Delta

## MODIFIED Requirements

### Requirement: Проверка наличия flameshot
Роль `flameshot` НЕ устанавливает пакеты; она SHALL read-only проверять (в т.ч. в check-режиме) пакет `media-gfx/flameshot` из манифеста `packages` defaults роли модуём `portage_state` (spec `system/package-manifest`) — запись манифеста задаёт нестабильный keyword и USE `imgur` — и падать drift-отчётом до деплоя файлов, если пакет отсутствует или не совпадает с манифестом. Установка/починка — через mcp-gentoo с разрешения оператора.

#### Scenario: flameshot не установлен
- **WHEN** пакет `media-gfx/flameshot` отсутствует на хосте
- **THEN** роль завершается ошибкой до деплоя файлов, ничего не устанавливается

#### Scenario: Расхождение сборки с манифестом
- **WHEN** установленный пакет `media-gfx/flameshot` собран не с теми USE/keyword, что заявлены в манифесте
- **THEN** роль завершается ошибкой с drift-отчётом до деплоя файлов