# WHEN.md — zigbee2mqtt

- **Дата сноса:** 2026-12-22
- **Причина:** роль устарела (решение оператора).
- **Откуда исключена:**
  - Плейбук `deploy-iot.yaml` (play `pi-iot`): удалена строка
    `- { role: zigbee2mqtt, tags: zigbee2mqtt }` (тег `zigbee2mqtt` ушёл вместе с ней).
  - `host_vars/pi-iot.yaml`: удалён DNS-алиас `zigbee2mqtt` из `network → dns.aliases`
    (решение оператора; при следующем деплое `network_interfaces` алиас пропадёт с хоста).
  - `host_vars/gate/main.yaml`: удалены ключи `zigbee2mqtt_*` (роль на gate никогда
    не деплоилась — остаточные переменные).
  - Другие роли и inventory-группы: включений не найдено.
- **Сопутствующие переменные:**
  - Перенесено вместе с ролью (удалено из активных host_vars, значения зафиксированы здесь;
    наборы в `host_vars/pi-iot.yaml` и `host_vars/gate/main.yaml` были идентичны):
    - `zigbee2mqtt_root: /opt/zigbee2mqtt`
    - `zigbee2mqtt_user: iot`
    - `zigbee2mqtt_serial: /dev/ttyAMA0`
    - `zigbee2mqtt_frontend_port: 8080`
    - `zigbee2mqtt_mqtt_port: "{{ mqtt_port }}"` (на момент сноса `mqtt_port: 1883`)
    - `zigbee2mqtt_config_path: /etc/zigbee2mqtt`
    - `zigbee2mqtt_config_file: "{{ zigbee2mqtt_config_path }}/config.yaml"`
    - `zigbee2mqtt_pan: 256` (комментарий в источнике: `# 0-16383`)
    - `zigbee2mqtt_channel: 26`
  - Осталось в активных vars: `mqtt_port`, `mosquitto_mqtt_port`, `iot_user`, `nodered_port`
    в тех же файлах (используются активными ролями mosquitto/nodered); DNS-алиасы
    `nodered`, `homed` в `host_vars/pi-iot.yaml` не тронуты.
  - Секреты остались в `vars/vault.yaml` (не переносились, значения не раскрываются):
    `mqtt_users.zigbee2mqtt.login`, `mqtt_users.zigbee2mqtt.pw` — читаются из
    `templates/opt/zigbee2mqtt/data/configuration.yaml.j2`.
- **Состояние на момент сноса:**
  - Установка из git checkout `https://github.com/Koenkk/zigbee2mqtt.git`, ветка `dev`
    (в tasks закомментированы `version: master` и `version: 1.33.2`), `npm ci` + `npm run build`.
  - systemd-юнит `zigbee2mqtt` (`/usr/bin/npm start`, user `iot`, group `tty`),
    frontend-порт 8080, MQTT `mqtt://localhost:1883`, конфиг `/etc/zigbee2mqtt/config.yaml`.
  - nginx reverse proxy через активную роль `nginx` (`simple_proxy`): target `zigbee2mqtt`
    → `127.0.0.1:8080` (локально на pi-iot).
  - Зависит от активных ролей: `nginx` (simple_proxy), `systemd_unit` (setup_service).
  - Состояние хоста при сносе НЕ менялось (снос только repo-side). Хост pi-iot на момент
    сноса выведен из строя и выключен (со слов оператора, 2026-12-22) — чистка хоста от
    сервиса не требуется.

## Чек-лист возврата

- [ ] Хост pi-iot выведен и выключен (2026-12-22): для возврата железо нужно заново вводить
      в строй; проверить, не переехал ли zigbee-адаптер (`/dev/ttyAMA0`) на другой хост.
- [ ] Актуальна ли ветка `dev` репозитория Koenkk/zigbee2mqtt под версию node/npm на хосте.
- [ ] Плейбук-точки: play `pi-iot` в `deploy-iot.yaml` на месте; секция `network → dns.aliases`
      в `host_vars/pi-iot.yaml` цела (алиасы `nodered`/`homed`) — вернуть `zigbee2mqtt` туда же.
- [ ] Восстановить ключи `zigbee2mqtt_*` в `host_vars/pi-iot.yaml` (значения выше).
- [ ] Секреты `mqtt_users.zigbee2mqtt` в `vars/vault.yaml` не удалены.
- [ ] Активные роли `nginx` (simple_proxy) и `systemd_unit` (setup_service) ещё в дереве.
- [ ] На pi-iot чистка не проводилась (хост выключен со старым состоянием) — при возврате на
      том же диске возможен конфликт с legacy-установкой; сверить состояние юнита/конфигов.