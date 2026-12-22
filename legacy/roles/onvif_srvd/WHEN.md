# WHEN.md — onvif_srvd

- **Дата сноса:** 2026-12-22
- **Причина:** роль устарела (решение оператора).
- **Откуда исключена:**
  - Плейбук `deploy-3dprint.yaml` (play `pi-camera-3dp`): строка
    `- { role: onvif_srvd, tags: onvif_srvd }`. Плейбук удалён из дерева в этом же
    change'е (хоста `pi-camera-3dp` в inventory нет).
  - `host_vars/pi-camera-3dp/network.yaml`: удалён DNS-алиас `flsun_onvif`
    из `network → dns.aliases` (алиас `flsun` — сам принтер — сохранён).
    Решение оператора.
  - host_vars/group_vars/inventory: других включений не найдено.
- **Сопутствующие переменные:**
  - Перенесено вместе с ролью: дефолт `onvif_srvd_build_path: /root/build/onvif_srvd`.
  - **Внимание:** список камер `onvif.cameras`, который циклом потребляется в
    `tasks/main.yaml`, в активном дереве не определён нигде — роль на момент
    сноса была нерабочей (dormant).
  - Секретов нет.
- **Состояние на момент сноса:**
  - Сборка из форка `https://github.com/Sheridan/onvif_srvd.git` →
    `/usr/local/bin/onvif_srvd` (копируется при изменении clone).
  - Пользователь `onvif`; systemd `onvif-daemon-<камера>` на каждую камеру из
    `onvif.cameras` (forking, pid-file `/run/onvif/`, scope onvif://www.onvif.org/...,
    `--ifs ethernet_0` — жёстко зашит).
  - Зависит от активных ролей: `system_user` (setup_user), `systemd_unit` (setup_service).
  - Никогда не была рабочей (onvif.cameras не определён); состояние хостов не менялось.

## Чек-лист возврата

- [ ] Подсистема 3D-печати/камер: хост `pi-camera-3dp` отсутствует в inventory — нужно вводить в строй.
- [ ] Определить/восстановить `onvif.cameras` (список камер: name, port, width, height, stream.main, type).
- [ ] Восстановить DNS-алиас `flsun_onvif` в `host_vars/pi-camera-3dp/network.yaml`.
- [ ] Плейбук-точка: `deploy-3dprint.yaml` удалён — recreate play.
- [ ] Форк `Sheridan/onvif_srvd` жив ли; `--ifs ethernet_0` может не совпадать с реальным именем интерфейса.
- [ ] Активные роли-зависимости: `system_user`, `systemd_unit` ещё в дереве.