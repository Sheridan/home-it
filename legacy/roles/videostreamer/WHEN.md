# WHEN.md — videostreamer

- **Дата сноса:** 2026-12-22
- **Причина:** роль устарела (решение оператора).
- **Откуда исключена:**
  - Плейбук `deploy-3dprint.yaml` (play `pi-camera-3dp`): строка
    `- { role: videostreamer, tags: videostreamer }`. Плейбук удалён из дерева
    в этом же change'е (хоста `pi-camera-3dp` в inventory нет).
  - host_vars/group_vars/inventory: других включений и переменных не найдено
    (список потоков зашит в tasks роли).
- **Сопутствующие переменные:**
  - Перенесено вместе с ролью: дефолт `videostreamer_build_path: /root/build/videostreamer`.
  - Не тронуто (решение оператора): `stream_paths` в `host_vars/pi-camera-3dp/cameras.yaml`
    — паттерн, используемый живыми ролями `video_processing`/`fail2ban`.
  - Секретов в активных vars нет; креды потоков зашиты в `tasks/main.yaml` роли
    (уехали вместе с ролью, здесь не дублируются).
- **Состояние на момент сноса:**
  - Сборка из `https://github.com/horgh/videostreamer.git` →
    `/usr/local/bin/videostreamer`; пользователь `videostreamer` (группы `users`, `video`).
  - systemd `videostreamer-<имя>` на каждый поток; потоки зашиты в `tasks/main.yaml`:
    `headcam` :6543 → rtsp-источник `10.0.0.42:8556/video0` (камера принтера,
    та же, что v4l2rtspserver `printer_head`), `sidecam` :6542 → rtsp-источник
    `10.0.0.172:554/live0.265`.
  - **Баг роли:** `tasks/Ubuntu/packages.yaml` использует `v4l2rtspserver_build_path`
    вместо `videostreamer_build_path` (copy-paste) — при возврате починить.
  - Зависит от активных ролей: `system_user` (setup_user), `systemd_unit` (setup_service).
  - Никогда не деплоилась; состояние хостов не менялось.

## Чек-лист возврата

- [ ] Подсистема 3D-печати/камер: хост `pi-camera-3dp` отсутствует в inventory — нужно вводить в строй.
- [ ] IP/креды rtsp-источников (10.0.0.42:8556, 10.0.0.172:554) могли измениться — сверить с фактической сетью камер.
- [ ] Плейбук-точка: `deploy-3dprint.yaml` удалён — recreate play.
- [ ] Починить баг `v4l2rtspserver_build_path` в `tasks/Ubuntu/packages.yaml`.
- [ ] Актуальность `horgh/videostreamer` (проект старый) под версию ОС на хосте.
- [ ] Активные роли-зависимости: `system_user`, `systemd_unit` ещё в дереве.