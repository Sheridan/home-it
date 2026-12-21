# workstation/pipewire Spec Delta

## MODIFIED Requirements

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