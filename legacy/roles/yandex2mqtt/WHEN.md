# WHEN.md — yandex2mqtt

- **Дата сноса:** 2026-12-22
- **Причина:** роль устарела (решение оператора).
- **Откуда исключена:**
  - Плейбук `deploy-iot.yaml` (play `pi-iot`): удалена строка
    `- { role: yandex2mqtt, tags: yandex2mqtt }` (тег `yandex2mqtt` ушёл вместе с ней).
  - `host_vars/gate/main.yaml`: удалены ключи `yandex2mqtt_*` (роль на gate никогда
    не деплоилась — остаточные переменные).
  - Другие роли и inventory-группы: включений не найдено.
- **Сопутствующие переменные:**
  - Перенесено вместе с ролью (удалено из `host_vars/gate/main.yaml`, значения зафиксированы здесь):
    - `yandex2mqtt_root: /opt/yandex2mqtt`
    - `yandex2mqtt_src: "/storage/data/sources/yandex2mqtt"`
    - `yandex2mqtt_user: iot`
    - `yandex2mqtt_mqtt_port: 1883`
    - `yandex2mqtt_web_port: 8443`
    - `yandex2mqtt_config_file: "{{ yandex2mqtt_root }}/config.js"`
  - Дефолты, которых не было в host_vars, живут в `defaults/main.yaml` самой роли
    (уехали вместе с ней): в т.ч. `yandex2mqtt_mqtt_topic: "yandex/controls"`.
  - Осталось в активных vars: `mqtt_port`, `iot_user` в `host_vars/gate/main.yaml`
    (используются другими ролями).
  - Секреты остались в `vars/vault.yaml` (не переносились, значения не раскрываются):
    `mqtt_users.yandex2mqtt.login/pw`, `yandex2mqtt_secrets.*` (skill_id, oauth_token,
    client.id/secret, user.login/pw) — читаются из `templates/opt/yandex2mqtt/config.js.j2`.
- **Состояние на момент сноса:**
  - Установка из git checkout `https://github.com/lasthead0/yandex2mqtt.git` (ветка не
    закреплена), rsync в `/opt/yandex2mqtt` (с исключением `config.js`), `npm install`.
  - systemd-юнит `yandex2mqtt` (`/usr/bin/npm start`, user `iot`, group `tty`),
    web-порт 8443, конфиг `/opt/yandex2mqtt/config.js`.
  - nginx: через активную роль `nginx` (`simple_proxy`) деплоился конфиг target `alice`
    на **gate** (`delegate_to: gate`, hoster `gate`): `pi-iot.sheridan-home.local:8443`,
    https. Host-side этот конфиг на gate остался — чистка отдельной операцией.
  - Зависит от активных ролей: `nginx` (simple_proxy), `systemd_unit` (setup_service).
  - Состояние хостов при сносе НЕ менялось (снос только repo-side). Хост pi-iot на момент
    сноса выведен из строя и выключен (со слов оператора, 2026-12-22) — чистка pi-iot не
    требуется; nginx-конфиг `alice` на gate указывает на мёртвый target и при желании
    чистится отдельной операцией по workflow/llm-operations.

## Чек-лист возврата

- [ ] Хост pi-iot выведен и выключен (2026-12-22): для возврата железо нужно заново вводить
      в строй; токен/скиллы Яндекс (Алиса) могли истечь — проверить на стороне Яндекса.
- [ ] Репозиторий lasthead0/yandex2mqtt ещё устанавливаем под версию node/npm на хосте.
- [ ] Плейбук-точки: play `pi-iot` в `deploy-iot.yaml` на месте.
- [ ] Восстановить ключи `yandex2mqtt_*` в `host_vars/` (значения выше; исторический набор
      лежал в `gate/main.yaml`, хотя роль деплоилась в play `pi-iot` — при возврате решить,
      где держать vars).
- [ ] Секреты `mqtt_users.yandex2mqtt` и `yandex2mqtt_secrets` в `vars/vault.yaml` не удалены.
- [ ] Конфиг nginx `alice` на gate: не чистился вручную при сносе — проверить фактическое
      состояние перед возвратом (возможен конфликт со старым конфигом).
- [ ] Активные роли `nginx` (simple_proxy) и `systemd_unit` (setup_service) ещё в дереве.