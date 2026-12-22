# WHEN.md — nodered

- **Дата сноса:** 2026-12-22
- **Причина:** роль устарела (решение оператора).
- **Откуда исключена:**
  - Плейбук `deploy-iot.yaml` (play `pi-iot`): строка
    `- { role: nodered, tags: nodered }`. Плейбук удалён из дерева в этом же change'е.
  - `host_vars/pi-iot.yaml`: удалён DNS-алиас `nodered` из `network → dns.aliases`
    (блок `dns:` удалён целиком вместе с алиасом `homed`; шаблон bind защищён
    проверкой `'dns' in interface`). Решение оператора.
  - `host_vars/pi-iot.yaml`, `host_vars/gate/main.yaml`: удалён ключ `nodered_port`.
  - Другие роли, inventory-группы: включений не найдено.
- **Сопутствующие переменные:**
  - Перенесено вместе с ролью (удалено из активных host_vars, значения зафиксированы здесь):
    - `host_vars/pi-iot.yaml`: `nodered_port: 1880`
    - `host_vars/gate/main.yaml`: `nodered_port: 1880` (остаточный: nodered на gate
      не деплоилась ни одним плейбуком)
  - Дефолт роли `nodered_port: 1880` уехал вместе с ролью.
  - Осталось в активных vars: `mqtt_port`, `iot_user` (те же файлы; `iot_user`
    потребляется ролью как пользователь node-red).
  - Секреты остались в `vars/vault.yaml` (не переносились, значения не раскрываются):
    `mqtt_users.nodered.login`, `mqtt_users.nodered.pw`, `telegram_secrets.*`
    (logger/alerter bot tokens, chat ids), `yandex_secrets.oauth_token` —
    потребляются как environment systemd-юнита.
- **Состояние на момент сноса:**
  - Установка скриптом `node-red/linux-installers`
    (`update-nodejs-and-nodered`, `--confirm-install --confirm-pi --nodered-user=iot`).
  - systemd `nodered-daemon` (replaces `nodered`), user/group `iot`,
    `NODE_OPTIONS=--max_old_space_size=2048`, `node-red-pi`; MQTT/telegram/yandex
    креды через environment.
  - nginx reverse proxy через активную роль `nginx` (`simple_proxy`):
    target `nodered` → `127.0.0.1:1880` (локально на pi-iot).
  - Зависит от активных ролей: `nginx` (simple_proxy), `systemd_unit` (setup_service).
  - Деплоилась только на pi-iot (выведен и выключен). Состояние хоста НЕ менялось.

## Чек-лист возврата

- [ ] Хост pi-iot выведен и выключен (2026-12-22): железо нужно заново вводить в строй.
- [ ] Плейбук-точка: `deploy-iot.yaml` удалён — recreate play `pi-iot`.
- [ ] Восстановить DNS-алиас `nodered` (блок `dns.aliases` в `host_vars/pi-iot.yaml`) и `nodered_port: 1880`.
- [ ] Секреты `mqtt_users.nodered.*`, `telegram_secrets.*`, `yandex_secrets.oauth_token` в vault не удалены.
- [ ] Апстрим-скрипт `node-red/linux-installers` на момент возврата может измениться — сверить.
- [ ] Активные роли `nginx` (simple_proxy) и `systemd_unit` ещё в дереве.
- [ ] MQTT-брокер (mosquitto) тоже legacy — для flows нужен живой broker (см. WHEN.md mosquitto).
- [ ] На pi-iot чистка не проводилась — при возврате на том же диске возможен конфликт с legacy-установкой.