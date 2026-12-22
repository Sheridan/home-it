# WHEN.md — homed

- **Дата сноса:** 2026-12-22
- **Причина:** роль устарела (решение оператора).
- **Откуда исключена:**
  - Плейбук `deploy-iot.yaml` (play `pi-iot`): строка
    `- { role: homed, tags: homed }`. Плейбук удалён из дерева в этом же change'е.
  - `host_vars/pi-iot.yaml`: удалён DNS-алиас `homed` из `network → dns.aliases`
    (вместе с алиасом `nodered` блок `dns:` удалён целиком; шаблон bind защищён
    проверкой `'dns' in interface`, отсутствие блока ничего не ломает). Решение оператора.
  - `vars/network_services.yaml`: удалена служба firewall `homed`
    (`name: HOMEd`, порт 8042).
  - `group_vars/trusted.yaml`: удалён элемент `- homed` из `trusted_to_internet.services`.
  - `host_vars/gate/main.yaml`: удалены остаточные ключи `homed_*` (homed на gate
    не деплоилась ни одним плейбуком).
  - Другие роли и inventory-группы: включений не найдено.
- **Сопутствующие переменные:**
  - Перенесено вместе с ролью (удалено из активных host_vars, значения зафиксированы здесь):
    - `host_vars/gate/main.yaml` (реликт): `homed_port: /dev/ttyAMA0`,
      `homed_frontend_port: 8081`, `homed_mqtt_port: 1883`, `homed_channel: 26`,
      `homed_data_root: /var/lib/homed`, `homed_user: iot`
    - `vars/network_services.yaml`: `homed: { name: HOMEd, ports: [8042] }`
  - На pi-iot своих переопределений `homed_*` не было — действовали дефолты роли
    (уехали вместе с ролью): `homed_port: tcp://10.0.0.68:6638`, frontend 8081,
    mqtt 1883, channel 12, log/data roots `/var/log/homed`, `/var/lib/homed`,
    user `iot`, `homed_zigbee_src: /storage/data/sources/homed/zigbee`,
    `homed_pan_id: 0x0104`, `homed_zigbee_key` — литерал в дефолтах роли
    (см. `TODO.md`: похож на настоящий ключ; после сноса лежит в
    `legacy/roles/homed/defaults/main.yaml`).
  - Осталось в активных vars: `mqtt_port`, `iot_user` (host_vars pi-iot/gate).
  - Секреты остались в `vars/vault.yaml` (не переносились, значения не раскрываются):
    `homed_secrets.cloud.id`, `homed_secrets.cloud.token`, `homed_secrets.web.login`,
    `homed_secrets.web.pw`, `mqtt_users.homed.login`, `mqtt_users.homed.pw`.
- **Состояние на момент сноса:**
  - HOMEd (умный дом): apt-репозиторий `apt.homed.dev` (apt_key + apt_repository —
    `DEPRECATION.md` записи 3–4; при возврате починить по реестру), пакет `homed`.
  - Четыре демона: `homed-zigbee` (git checkout `u236/homed-service-zigbee.git`,
    ветка по тегам), `homed-web`, `homed-cloud`, `homed-custom`; systemd-юниты
    `homed-*-daemon`, user `iot`; ротация логов в `/var/log/homed/*.log`.
  - Zigbee-ключ/pan-id — в дефолтах роли открытым текстом (TODO.md).
  - Деплоилась только на pi-iot (выведен и выключен). Состояние хоста НЕ менялось.

## Чек-лист возврата

- [ ] Хост pi-iot выведен и выключен (2026-12-22): железо нужно заново вводить в строй.
- [ ] Плейбук-точка: `deploy-iot.yaml` удалён — recreate play `pi-iot`.
- [ ] Восстановить DNS-алиас `homed` (блок `dns.aliases` в `host_vars/pi-iot.yaml`).
- [ ] Восстановить службу `homed` в `vars/network_services.yaml` и `- homed` в `group_vars/trusted.yaml` (порт 8042).
- [ ] **Безопасность:** `homed_zigbee_key` в дефолтах — литерал, похожий на настоящий ключ (TODO.md): перенести в vault до первого деплоя.
- [ ] Секреты `homed_secrets.*`, `mqtt_users.homed.*` в `vars/vault.yaml` не удалены.
- [ ] `DEPRECATION.md` записи 3–4 (apt_key/apt_repository homed): починить до первого деплоя.
- [ ] Источник zigbee-данных: репозиторий `u236/homed-service-zigbee` и sandbox `sandbox.u236.org/homed-zigbee` (ссылка в дефолтах) — живы ли.
- [ ] На pi-iot чистка не проводилась — при возврате на том же диске возможен конфликт с legacy-установкой.