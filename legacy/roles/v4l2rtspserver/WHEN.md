# WHEN.md — v4l2rtspserver

- **Дата сноса:** 2026-12-22
- **Причина:** роль устарела (решение оператора).
- **Откуда исключена:**
  - Плейбук `deploy-3dprint.yaml` (play `pi-camera-3dp`): строка
    `- { role: v4l2rtspserver, tags: v4l2rtspserver }`. Плейбук удалён из дерева
    в этом же change'е (хоста `pi-camera-3dp` в inventory нет).
  - `host_vars/pi-camera-3dp/cameras.yaml`: удалён блок `v4l2rtspserver_cameras`
    (решение оператора; `stream_paths` в том же файле сохранён — используется
    живыми ролями `video_processing`/`fail2ban`).
  - host_vars/group_vars/inventory: других включений не найдено.
- **Сопутствующие переменные:**
  - Перенесено вместе с ролью (удалено из активных host_vars, значение зафиксировано здесь):
    - `host_vars/pi-camera-3dp/cameras.yaml`: `v4l2rtspserver_cameras` — одна камера
      `printer_head`: `device: /dev/video0`, `port: 8556`,
      `stream: { type: MJPG, width: 1920, height: 1080 }`,
      `login/pw: {{ printer_head_camera_secrets.login/pw }}`
  - Осталось в активных vars: `stream_paths` (там же: high/low → порт 8556,
    путь `printer_head` — живые `video_processing`/`fail2ban` строят view-wall
    по этому паттерну; при возврате роли rtsp-источник для wall'а должен быть снова жив).
  - Секреты остались в `vars/vault.yaml` (не переносились, значения не раскрываются):
    `printer_head_camera_secrets.login`, `printer_head_camera_secrets.pw`.
  - Дефолты роли уехали вместе с ней: `v4l2rtspserver_build_path: /root/build/v4l2rtspserver`
    и placeholder-список `v4l2rtspserver_cameras`.
- **Состояние на момент сноса:**
  - Сборка из `https://github.com/mpromonet/v4l2rtspserver.git` (cmake Release) →
    `/usr/local/bin/v4l2rtspserver`; пакеты v4l-utils, livemedia-utils, cmake, v4l2loopback-utils.
  - Пользователь `rtspserver` (группы `users`, `video`); systemd
    `v4l2-rtsp-daemon-<камера>` на каждую камеру (`-u <name> -P <port> -U login:pw
    -f<format> -W -H <device>`), workdir `/run/v4l2rtspserver_<камера>`.
  - Зависит от активных ролей: `system_user` (setup_user), `systemd_unit` (setup_service).
  - Никогда не деплоилась на живой хост (pi-camera-3dp нет в inventory); состояние хостов не менялось.

## Чек-лист возврата

- [ ] Подсистема 3D-печати/камер: хост `pi-camera-3dp` отсутствует в inventory — нужно вводить в строй.
- [ ] Восстановить `v4l2rtspserver_cameras` в `host_vars/pi-camera-3dp/cameras.yaml` (значение выше).
- [ ] Секреты `printer_head_camera_secrets.*` в `vars/vault.yaml` не удалены.
- [ ] Устройство `/dev/video0` на pi-camera-3dp могло сменить имя/камеру — сверить.
- [ ] Потребители `stream_paths` (`video_processing`, view-wall) ожидают rtsp на порту 8556 с путём `printer_head` — сохранить совместимость.
- [ ] Плейбук-точка: `deploy-3dprint.yaml` удалён — recreate play.
- [ ] Активные роли-зависимости: `system_user`, `systemd_unit` ещё в дереве.