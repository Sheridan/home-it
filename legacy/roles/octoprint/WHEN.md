# WHEN.md — octoprint

- **Дата сноса:** 2026-12-22
- **Причина:** роль устарела (решение оператора).
- **Откуда исключена:**
  - Плейбук `deploy-3dprint.yaml` (play `pi-camera-3dp`): строка
    `- { role: octoprint, tags: octoprint }`. Плейбук удалён из дерева в этом же
    change'е (хоста `pi-camera-3dp` в inventory нет).
  - `host_vars/pi-camera-3dp/network.yaml`: удалён DNS-алиас `octoprint`
    из `network → dns.aliases` (алиас `flsun` сохранён). Решение оператора.
  - Активная роль `prometheus`: scrape-job `octoprint` удалён из
    `roles/prometheus/templates/etc/prometheus/prometheus.yaml.j2` (target
    `octoprint`, путь `/plugin/prometheus_exporter/metrics`; apikey был
    захардкожен в шаблоне и ушёл вместе с job'ом — при возврате брать из истории
    git или завести новый). Решение оператора.
  - host_vars/group_vars/inventory: других включений не найдено.
- **Сопутствующие переменные:**
  - Перенесено вместе с ролью: дефолты `octoprint.username: "{{ octoprint_username }}"`,
    `octoprint.listen.path: /home/{{ octoprint_username }}/application`,
    `octoprint.virtualenv` (path/python).
  - **Внимание:** `octoprint_username` в активном дереве не определён нигде
    (источник на момент сноса неизвестен).
  - Не тронуто (решение оператора): `stream_paths` в `host_vars/pi-camera-3dp/cameras.yaml`
    — паттерн, используемый живыми ролями `video_processing`/`fail2ban`.
  - Секретов в роли нет (apikey prometheus-джобы был в шаблоне prometheus, не в vault).
- **Состояние на момент сноса:**
  - OctoPrint через pip virtualenv; пользователь из `octoprint_username`
    (группы `dialout`, `tty`); systemd `octoprint` (`octoprint serve --host ... --port ...`).
  - nginx reverse proxy через активную роль `nginx` (`simple_proxy`):
    target `octoprint` → `{{ octoprint.listen.host }}:{{ octoprint.listen.port }}`, `to: internal`.
  - Мониторинг: prometheus-джоба на хостах, где живёт prometheus (gate/servers/
    workstations), удалена из шаблона; при следующем деплое prometheus на активные
    хосты таргет пропадёт из конфига (отдельная операция по workflow/llm-operations).
  - Зависит от активных ролей: `system_user`, `nginx` (simple_proxy), `systemd_unit`.
  - Никогда не деплоилась на живой хост (pi-camera-3dp нет в inventory); состояние хостов не менялось.

## Чек-лист возврата

- [ ] Подсистема 3D-печати: хост `pi-camera-3dp` отсутствует в inventory — нужно вводить в строй.
- [ ] Определить/восстановить `octoprint_username`.
- [ ] Восстановить DNS-алиас `octoprint` в `host_vars/pi-camera-3dp/network.yaml`.
- [ ] Плейбук-точка: `deploy-3dprint.yaml` удалён — recreate play.
- [ ] Мониторинг: при возврате восстановить scrape-job в prometheus-шаблоне (apikey — из истории git или новый; деплой prometheus на gate — отдельная операция).
- [ ] Активные роли-зависимости: `system_user`, `nginx` (simple_proxy), `systemd_unit` ещё в дереве.