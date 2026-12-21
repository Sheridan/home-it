# pipewire Specification

## Purpose

Определяет звуковой стек Wayland-workstation ролью `pipewire`: read-only проверку аудиостока (PipeWire/Wireplumber и утилиты) по пакетному манифесту роли, системную конфигурацию ALSA-нод и политики маршрутизации Wireplumber, описанные в переменных хоста.

## Requirements

### Requirement: Проверка PipeWire вместо PulseAudio
Роль `pipewire` НЕ устанавливает пакеты (установка — вне роли, через mcp-gentoo с разрешения оператора); она SHALL read-only проверять (в т.ч. в check-режиме) аудиостек по манифесту `packages` defaults роли модуём `portage_state`: `media-video/pipewire`, `media-video/wireplumber`, `media-sound/alsa-utils`, `media-sound/easyeffects`, и падать drift-отчётом при расхождении. На хостах `workstations_wayland` роль `pulseaudio` не применяется; системные конфиги `/etc/pulse/*` не используются.

#### Scenario: PipeWire-стек на spc
- **WHEN** роль `pipewire` применена к spc
- **THEN** все атомы манифеста прошли проверку (matches), пользовательские юниты `pipewire.socket`/`pipewire.service`/`wireplumber.service` включены (дистрибутивные пресеты, роль их не изменяет), сервисы работают в сессии

#### Scenario: Атом аудиостока отсутствует
- **WHEN** на хосте отсутствует один из пакетов манифеста (например `media-sound/easyeffects`)
- **THEN** роль завершается ошибкой с drift-отчётом до деплоя конфигурации, ничего не устанавливается

### Requirement: ALSA-конфигурация устройств из переменных
Роль `pipewire` SHALL деплоить файлы `/etc/pipewire/alsa.conf.d/` из переменной `pipewire.dgx`: для spc — определение отдельных нод Xonar DGX (Line-In как Audio/Source, Analog Output как Audio/Sink) с фиксированными `node.name` и описаниями.

#### Scenario: Ноды Xonar DGX
- **WHEN** конфигурация деплоится на spc
- **THEN** `/etc/pipewire/alsa.conf.d/99-xonar-dgx.conf` содержит ноды `alsa_input.pci-0000_07_04.0.linein-stereo` и `alsa_output.pci-0000_07_04.0.analog-stereo`

### Requirement: Политики Wireplumber из переменных
Роль `pipewire` SHALL деплоить правила `/etc/wireplumber/main.lua.d/` из переменных `pipewire.default_nodes`, `pipewire.priority_devices` и `pipewire.disabled_devices`: устройства аудиосистемы по умолчанию (sink/source), приоритеты звуковых карт и отключение выбранных устройств (для spc — дефолты на Xonar DGX, приоритеты DGX=200/PCH=100, отключён HDMI GA104).

#### Scenario: Дефолтное устройство и приоритеты
- **WHEN** конфигурация деплоится на spc, после перезапуска сессии пользователь открывает микшер
- **THEN** sink/source по умолчанию — аналоговые ноды Xonar DGX, карта GA104 (HDMI) отсутствует в списке устройств

#### Scenario: Дистрибутивный файл Wireplumber не перезаписывается
- **WHEN** роль деплоит правила wireplumber
- **THEN** файл `wireplumber.conf.d/gentoo-sound-server-enable-audio-bluetooth.conf` остаётся необработанным ролью
