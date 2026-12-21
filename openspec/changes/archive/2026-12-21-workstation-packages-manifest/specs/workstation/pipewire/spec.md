# workstation/pipewire Spec Delta

## MODIFIED Requirements

### Requirement: Проверка PipeWire вместо PulseAudio
Роль `pipewire` НЕ устанавливает пакеты (установка — вне роли, через mcp-gentoo с разрешения оператора); она SHALL read-only проверять (в т.ч. в check-режиме) аудиостек по манифесту `packages` defaults роли модуём `portage_state`: `media-video/pipewire`, `media-video/wireplumber`, `media-sound/alsa-utils`, `media-sound/easyeffects`, и падать drift-отчётом при расхождении. На хостах `workstations_wayland` роль `pulseaudio` не применяется; системные конфиги `/etc/pulse/*` не используются.

#### Scenario: PipeWire-стек на spc
- **WHEN** роль `pipewire` применена к spc
- **THEN** все атомы манифеста прошли проверку (matches), пользовательские юниты `pipewire.socket`/`pipewire.service`/`wireplumber.service` включены (дистрибутивные пресеты, роль их не изменяет), сервисы работают в сессии

#### Scenario: Атом аудиостока отсутствует
- **WHEN** на хосте отсутствует один из пакетов манифеста (например `media-sound/easyeffects`)
- **THEN** роль завершается ошибкой с drift-отчётом до деплоя конфигурации, ничего не устанавливается