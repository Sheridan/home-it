# workstation/wayland Spec Delta

## MODIFIED Requirements

### Requirement: Проверка готовности сессии
Роли Wayland-стека НЕ устанавливают пакеты (установка/починка — через mcp-gentoo с разрешения оператора); каждая роль SHALL перед деплоем read-only проверять (в т.ч. в `--check`-режиме) пакетный манифест `packages` defaults своей роли модуём `portage_state` (spec `system/package-manifest`) и завершаться ошибкой с drift-отчётом, если любой из пакетов роли отсутствует или не совпадает с манифестом; при этом ни один файл конфигурации не изменяется.

#### Scenario: Всё установлено
- **WHEN** роль `wayland` выполняется на хосте, где пакеты манифеста роли (`sys-apps/xdg-desktop-portal`, `sys-apps/xdg-desktop-portal-gtk`, `gui-libs/xdg-desktop-portal-hyprland`) установлены и соответствуют манифесту
- **THEN** проверка проходит, ни один пакет не устанавливается, деплой продолжается

#### Scenario: Что-то отсутствует
- **WHEN** на хосте отсутствует пакет портала hyprland (или любой другой атом манифеста роли)
- **THEN** роль завершается с ошибкой, в drift-отчёте перечислены отсутствующие/расходящиеся атомы, ни один файл конфигурации не изменён

### Requirement: Доступность Screenshot-портала через Access-бэкенд
Роль `wayland` SHALL деплоить в пользовательский `portals.conf` явный выбор бэкенда `org.freedesktop.impl.portal.Access=gtk` и SHALL включать пакет `sys-apps/xdg-desktop-portal-gtk` (поставляющий `/usr/share/xdg-desktop-portal/portals/gtk.portal`) в пакетный манифест `packages` defaults роли. Без Access-бэкенда фронтенд порталов не экспортирует `org.freedesktop.portal.Screenshot`, и захват экрана через портал недоступен.

#### Scenario: Чеклист требует gtk-портал
- **WHEN** роль `wayland` выполняется на хосте без установленного пакета `sys-apps/xdg-desktop-portal-gtk`
- **THEN** роль завершается ошибкой с drift-отчётом по атому, ни один файл конфигурации не изменён

#### Scenario: Print запускает захват через портал
- **WHEN** роль `wayland` применена к хосту, сессия перезапущена, и пользователь нажимает Print (запуск `flameshot gui`)
- **THEN** на шине присутствует интерфейс `org.freedesktop.portal.Screenshot`, Flameshot не печатает «Не существует интерфейса org.freedesktop.portal.Screenshot» и оверлей захвата появляется