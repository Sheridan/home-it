# WHEN.md — mosquitto

- **Дата сноса:** 2026-12-22
- **Причина:** роль устарела (решение оператора).
- **Откуда исключена:**
  - Плейбук `deploy-iot.yaml` (play `pi-iot`): строка
    `- { role: mosquitto, tags: mosquitto }`. Сам плейбук удалён из дерева
    в этом же change'е (был единственным носителем включений mosquitto/nodered/homed/mqtt-exporter).
  - `host_vars/pi-iot.yaml`: удалён ключ `mosquitto_mqtt_port` (решение оператора).
  - `host_vars/gate/main.yaml`: удалён ключ `mosquitto_mqtt_port` (остаточный:
    mosquitto на gate не деплоилась ни одним плейбуком).
  - Другие роли, inventory-группы: включений не найдено.
- **Сопутствующие переменные:**
  - Перенесено вместе с ролью (удалено из активных host_vars, значения зафиксированы здесь):
    - `host_vars/pi-iot.yaml`: `mosquitto_mqtt_port: "{{ mqtt_port }}"`
      (на момент сноса `mqtt_port: 1883`)
    - `host_vars/gate/main.yaml`: `mosquitto_mqtt_port: "{{ mqtt_port }}"` (аналогично)
  - Осталось в активных vars: `mqtt_port: 1883`, `iot_user: iot` в тех же файлах
    (общие ключи, решение оператора). Дефолт роли `mosquitto_mqtt_port: 1883`
    уехал вместе с ролью.
  - Секреты остались в `vars/vault.yaml` (не переносились, значения не раскрываются):
    `mqtt_users.*` — `templates/etc/mosquitto/auth.txt.j2` рендерит всех пользователей.
- **Состояние на момент сноса:**
  - MQTT-брокер из apt-репозитория `repo.mosquitto.org/debian` (apt_key +
    apt_repository — `DEPRECATION.md` записи 1–2; при возврате починить по реестру).
  - Конфиги: `/etc/mosquitto/mosquitto.conf` (listener на 127.0.0.1 + все
    интерфейсы `internal_*` из `network` host_vars — `conf.d/main.conf.j2`),
    auth `/etc/mosquitto/auth.txt` + `conf.d/auth.conf` (`mosquitto_passwd -U`).
  - systemd-юнит `mosquitto`. Зависимых активных ролей нет (роль самодостаточна).
  - Деплоилась только на pi-iot; pi-iot на момент сноса выведен из строя и
    выключен (отмечено в WHEN.md zigbee2mqtt). Состояние хоста НЕ менялось.

## Чек-лист возврата

- [ ] Хост pi-iot выведен и выключен (2026-12-22): железо нужно заново вводить в строй.
- [ ] Плейбук-точка: `deploy-iot.yaml` удалён — recreate play `pi-iot` или включение в другой плейбук.
- [ ] Восстановить `mosquitto_mqtt_port` в `host_vars/pi-iot.yaml` (значение выше; при необходимости на gate).
- [ ] Секреты `mqtt_users.*` в `vars/vault.yaml` не удалены (потребитель — broker auth).
- [ ] `DEPRECATION.md` записи 1–2 (apt_key/apt_repository mosquitto): починить до первого деплоя или осознанно принять.
- [ ] Роль `network_interfaces`/`network` host_vars (интерфейсы `internal_*`) ещё в дереве — от них зависит listener-конфиг.
- [ ] На pi-iot чистка не проводилась (хост выключен со старым состоянием) — при возврате на том же диске возможен конфликт с legacy-установкой.