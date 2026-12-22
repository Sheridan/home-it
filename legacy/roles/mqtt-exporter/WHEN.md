# WHEN.md — mqtt-exporter

- **Дата сноса:** 2026-12-22
- **Причина:** решение оператора в рамках сноса 2026-12-22: единственное включение
  роли было в `deploy-iot.yaml` (play `pi-iot`), плейбук удалён — роль осиротела;
  при этом её конфиг подписан на zigbee-топики `homed/fd/zigbee/+`, а источник
  (роль `homed`) тоже уведена в legacy. Оператор подтвердил снос вместе с остальными
  ролями (11-я роль в этом change'е).
- **Откуда исключена:**
  - Плейбук `deploy-iot.yaml` (play `pi-iot`): строка
    `- { role: mqtt-exporter, tags: mqtt-exporter }`. Плейбук удалён из дерева
    в этом же change'е.
  - Других включений (плейбуки, другие роли, inventory-группы) не найдено.
- **Сопутствующие переменные:**
  - Перенесено вместе с ролью: ничего из активных vars (ключей mqtt_exporter_* в
    host_vars/group_vars не было).
  - Дефолты роли уехали вместе с ней: `mqtt_exporter_user: prometheus`,
    `mqtt_exporter_port: 9183`, `mqtt_exporter_mqtt_port: 1883`.
  - Секреты остались в `vars/vault.yaml` (не переносились, значения не раскрываются):
    `mqtt_users.exporter.login`, `mqtt_users.exporter.pw`.
- **Состояние на момент сноса:**
  - Пакет `prometheus-mqtt-exporter` (apt); конфиг `/etc/mqtt-exporter.yaml`:
    подписка на `homed/fd/zigbee/+`, метрики `zigbee_device_{power,voltage,current,
    energy,battery_percent,temperature,humidity,link_quality,status}`; MQTT
    `tcp://localhost:1883`, user из vault.
  - systemd `mqtt-exporter` (replaces `prometheus-mqtt-exporter`), user `prometheus`.
  - При деплое регистрировалась в prometheus на gate через активную роль `prometheus`
    (`tasks_from: connect_exporter`, `delegate_to: gate`): file_sd target
    `<host>_mqtt_exporter:9183`, job `mqtt_exporter`. На хосте gate могла остаться
    file_sd-запись для pi-iot (состояние хоста, не repo — не чистилось; при
    надобности отдельная операция по workflow/llm-operations).
  - Деплоилась только на pi-iot (выведен и выключен). Состояние хоста НЕ менялось.

## Чек-лист возврата

- [ ] Хост pi-iot выведен и выключен (2026-12-22): железо нужно заново вводить в строй.
- [ ] Источник метрик: MQTT broker (mosquitto — тоже legacy) и zigbee-топики homed
      (homed — тоже legacy; см. WHEN.md mosquitto/homed/zigbee2mqtt).
- [ ] Плейбук-точка: `deploy-iot.yaml` удалён — recreate play `pi-iot`.
- [ ] Секреты `mqtt_users.exporter.*` в `vars/vault.yaml` не удалены.
- [ ] File_sd-запись `<pi-iot>_mqtt_exporter` на gate (если есть на хосте) — удалить при чистке хоста (отдельная операция).
- [ ] Активные роли-зависимости: `prometheus` (connect_exporter), `systemd_unit` ещё в дереве.