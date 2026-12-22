# WHEN.md — klipper

- **Дата сноса:** 2026-12-22
- **Причина:** роль устарела (решение оператора).
- **Откуда исключена:**
  - Плейбук `deploy-3dprint.yaml` (play `pi-camera-3dp`): единственная ссылка —
    закомментированная строка `# - { role: klipper, tags: klipper }`. Плейбук
    удалён из дерева в этом же change'е (хоста `pi-camera-3dp` в inventory нет).
  - host_vars/group_vars/inventory: включений и переменных не найдено.
- **Сопутствующие переменные:**
  - Перенесено вместе с ролью: ничего из активных vars (ключей klipper_* в
    host_vars/group_vars не было).
  - Дефолты роли уехали вместе с ней: `klipper.username: "{{ klipper_username }}"`,
    `klipper.virtualenv.path: /home/klipper/klipper_environment`,
    `klipper.source_path: /home/{{ klipper_username }}/klipper_sources`.
  - **Внимание:** `klipper_username` в активном дереве не определён нигде
    (источник на момент сноса неизвестен — возможно, был в vault или не определялся
    вовсе; роль в таком виде была нерабочей).
  - Секретов в роли нет.
- **Состояние на момент сноса:**
  - Klipper (прошивка 3D-принтера): git checkout `KevinOConnor/klipper`,
    virtualenv, systemd-юнит `klipper` (`klippy.py klipper.cfg -l /var/log/klipper/main.log`,
    restart on-failure), лог-ротация через активную роль `logrotate`.
  - Внутри роли — хендлер `restart neolink` (перезпуск сервиса neolink; связь с
    ролью neolink, обе теперь legacy).
  - Зависит от активных ролей: `system_user` (setup_user), `logrotate` (rotate),
    `systemd_unit` (setup_service).
  - Никогда не деплоилась (ссылка была закомментирована, хост отсутствует в inventory);
    состояние хостов не менялось.

## Чек-лист возврата

- [ ] Подсистема 3D-печати: хост `pi-camera-3dp` отсутствует в inventory — нужно вводить в строй.
- [ ] Определить/восстановить `klipper_username` (в активном дереве на момент сноса отсутствовал).
- [ ] Плейбук-точка: `deploy-3dprint.yaml` удалён — recreate play или включение в другой плейбук.
- [ ] Связка с `neolink` (хендлер `restart neolink` внутри роли): нужна ли при возврате.
- [ ] Актуальность `KevinOConnor/klipper` и python-venv под версию ОС на хосте.
- [ ] Активные роли-зависимости: `system_user`, `logrotate`, `systemd_unit` ещё в дереве.