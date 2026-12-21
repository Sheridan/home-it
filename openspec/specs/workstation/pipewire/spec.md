# pipewire Specification

## Purpose

Определяет звуковой стек Wayland-workstation ролью `pipewire`: read-only проверку аудиостока (PipeWire/Wireplumber и утилиты) по пакетному манифесту роли, системную конфигурацию ALSA-нод и политики маршрутизации Wireplumber, описанные в переменных хоста.

## Requirements

### Requirement: Проверка PipeWire вместо PulseAudio
Роль `pipewire` НЕ устанавливает пакеты (это делает пользователь); она SHALL проверять наличие `pipewire`, `wireplumber` и утилит управления звуком (alsa-утилиты `alsactl`/`amixer`, easyeffects) — списком из переменных, read-only способом, работающим в check-режиме. На хостах `workstations_wayland` роль `pulseaudio` не применяется, и системные конфиги `/etc/pulse/*` такими хостами не используются.

#### Scenario: PipeWire-стек на spc
- **WHEN** роль `pipewire` применена к spc
- **THEN** все бинарники из списка найдены проверкой, пользовательские юниты `pipewire.socket`/`pipewire.service`/`wireplumber.service` включены (дистрибутивные пресеты, роль их не изменяет), сервисы работают в сессии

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
