# WHEN.md — neolink

- **Дата сноса:** 2026-12-22
- **Причина:** роль устарела (решение оператора).
- **Откуда исключена:**
  - Плейбук `deploy-3dprint.yaml` (play `pi-camera-3dp`): строка
    `- { role: neolink, tags: neolink }`. Плейбук удалён из дерева в этом же
    change'е (хоста `pi-camera-3dp` в inventory нет).
  - host_vars/group_vars/inventory: других включений и переменных не найдено.
- **Сопутствующие переменные:**
  - Перенесено вместе с ролью: ничего (vars в host_vars/group_vars не найдены).
  - **Внимание:** шаблон `/etc/neolink.toml` итерирует `groups.cameras` и берёт
    камеры с флагом `neolink: true` в hostvars (`hostvars[camera].neolink |
    default(False)`) — на момент сноса ни один хост этого флага не устанавливал
    (роль dormant). `camera_interface` выводится из `network` хоста-камеры.
  - Секретов в активных vars нет; в шаблоне зашиты дефолты `admin`/`admin`
    (пользователь RTSP-сервера neolink) и пустой пароль камеры — при возврате
    вынести в vault.
- **Состояние на момент сноса:**
  - neolink — RTSP-провайдер для камер (конфиг `/etc/neolink.toml`: `[[cameras]]`
    с address `<ip>:9000`, `[[users]]`); пользователь `neolink`; systemd-юнит.
  - Зависит от активных ролей: `system_user` (setup_user), `systemd_unit` (setup_service).
  - внутри legacy-роли `klipper` был хендлер `restart neolink` (обе роли теперь legacy).
  - Никогда не деплоилась; состояние хостов не менялось.

## Чек-лист возврата

- [ ] Подсистема 3D-печати/камер: хост `pi-camera-3dp` отсутствует в inventory — нужно вводить в строй.
- [ ] Установить флаг `neolink: true` host_vars хотя бы одной камеры из группы `cameras` (иначе шаблон сгенерирует пустой список).
- [ ] Плейбук-точка: `deploy-3dprint.yaml` удалён — recreate play.
- [ ] Зашитые `admin`/`admin` в шаблоне — вынести в vault при возврате.
- [ ] Актуальность пакета neolink и формата конфига (toml-схема менялась между версиями).
- [ ] Активные роли-зависимости: `system_user`, `systemd_unit` ещё в дереве.