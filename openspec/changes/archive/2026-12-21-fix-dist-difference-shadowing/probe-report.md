# Отчёт проб резолвинга dist_difference (задача 4.1, design D6)

Дата: 2026-12-21. Все прогоны по хосту gate — read-only: `--check --limit gate`.

## Условия прогонов

- Temp-плейбуки (вне репозитория, `/tmp/opencode/dist-probe/`, удалены после проб):
  - `probe-min.yaml` — роли `[nginx, node_exporter, dist_probe_reader]`;
  - `probe-min-rev.yaml` — роли `[node_exporter, nginx, dist_probe_reader]`;
  - `probe-full.yaml` — полный список ролей deploy-gate.yaml + `dist_probe_reader`
    (vars_files абсолютными путями; см. «Побочное наблюдение»).
- Роль-ридер `dist_probe_reader` — кросс-ролевой читатель (сама НЕ объявляет
  `dist_difference`); debug-задача печатает `keys` и полное effective-значение.
- Реальные роли вне репозитория подключены через
  `ANSIBLE_ROLES_PATH=<repo>/roles:/tmp/opencode/dist-probe/roles`, кастомные
  модули/lookup — `ANSIBLE_LIBRARY=<repo>/library`,
  `ANSIBLE_LOOKUP_PLUGINS=<repo>/lookup_plugins`.
  Реальный `deploy-gate.yaml` запускался без env-переопределений (из корня репозитория).
- Состояния дерева: «до» — HEAD (defaults с `dist_difference`, group_vars-файла нет);
  «после» — task 1.1/1.2 применены. Для «до»-прогона 4.2 правки временно
  откатывались (копии сохранены, дерево восстановлено и сверено через `git diff --stat`).

## Результаты

### До правки — зависимость от порядка зафиксирована (design D1/D2)

| Проба | Порядок владельцев | Что видит ридер | RECAP |
|---|---|---|---|
| min A | nginx → node_exporter → reader | `keys=['node_exporter']` — только последний владелец | ok=37 changed=3 failed=0 |
| min B | node_exporter → nginx → reader | `keys=['nginx']` — только последний владелец | ok=37 changed=3 failed=0 |
| full (tags nginx,node_exporter) | все 36 ролей deploy-gate + reader | `keys=['nginx']` — cameras_site статически импортирует nginx (`simple_site`); defaults пере-применены даже при --tags-фильтре (правило 3, D1) | ok=37 changed=3 failed=0 |

Дословно (min A, до):

    keys=['node_exporter'] json={"node_exporter": {"user": {"Ubuntu": "prometheus", "Debian": "prometheus", "Gentoo": "node_exporter"}, "binary_path": {"Ubuntu": "/usr/bin/prometheus-node-exporter", "Debian": "/usr/bin/prometheus-node-exporter", "Gentoo": "/usr/sbin/node_exporter"}}}

Дословно (min B и full, до):

    keys=['nginx'] json={"nginx": {"user": {"Ubuntu": "www-data", "Gentoo": "nginx", "Debian": "www-data"}}}

### После правки — оба варианта показывают консолидованное значение (оба под-ключа)

| Проба | Порядок владельцев | Что видит ридер | RECAP |
|---|---|---|---|
| min A | nginx → node_exporter → reader | `keys=['nginx', 'node_exporter']` | ok=37 changed=3 failed=0 |
| min B | node_exporter → nginx → reader | `keys=['nginx', 'node_exporter']` | ok=37 changed=3 failed=0 |
| full (tags nginx,node_exporter) | все 36 ролей deploy-gate + reader | `keys=['nginx', 'node_exporter']` | ok=37 changed=3 failed=0 |

Дословно (все три, после):

    keys=['nginx', 'node_exporter'] json={"nginx": {"user": {"Ubuntu": "www-data", "Gentoo": "nginx", "Debian": "www-data"}}, "node_exporter": {"user": {"Ubuntu": "prometheus", "Debian": "prometheus", "Gentoo": "node_exporter"}, "binary_path": {"Ubuntu": "/usr/bin/prometheus-node-exporter", "Debian": "/usr/bin/prometheus-node-exporter", "Gentoo": "/usr/sbin/node_exporter"}}}

Резолвинг независим от порядка ролей и статических импортов — единый источник
`group_vars/all/dist_difference.yaml` виден ридеру нативно.

## Задача 4.2: deploy-gate.yaml --check --limit gate --tags nginx,node_exporter,cameras_site

- **После правки**: `ok=48 changed=4 unreachable=0 failed=1 skipped=8`;
  fatal: `systemd_unit : stream-to-m3u8-ip-camera-workshop-outdoor : Перезагрузка сервиса` —
  `Module failed: Could not find the requested service stream-to-m3u8-ip-camera-workshop-outdoor: host`.
- **До правки** (временный откат): байт-идентичный результат `ok=48 changed=4 failed=1`,
  тот же fatal → падение **существовало до change'а и не связан** с консолидацией
  `dist_difference` (значения не менялись; падающая задача не касается резолвинга переменной).
- Причина (read-only проверка на gate): `systemctl list-unit-files | grep stream-to-m3u8` —
  пусто; `/etc/systemd/system/stream-to-m3u8-*` отсутствуют; при этом
  `/usr/local/bin/video_stream_to_m3u8.sh` существует. В check-режиме template-задача
  установки юнита возвращает changed (юнита на хосте нет), а следующая systemd-задача
  («Перезагрузка сервиса») падает, потому что юнит на хосте не найден.
- Полная проба (full deploy-gate + reader) с tags `nginx,node_exporter,cameras_site`
  до reader'а не доходит по тому же существующему падению — поэтому полная проба
  после правки выполнена с tags `nginx,node_exporter` (полный список ролей в плей,
  задачи cameras_site отфильтрованы).
- Вывод: критерий verifying задачи 4.2 (`PLAY RECAP failed=0`) недостижим на текущем
  состоянии gate по причине вне области этого change'а; «идентично до и после» —
  подтверждено. Решение о дальнейших действиях — за оператором (см. сообщение агента).

## Побочное наблюдение (operational)

Несуществующие **относительные** пути в `vars_files` молча пропускаются (без ошибки):
первая версия `probe-full.yaml` (плейбук вне репозитория, относительные `vars/...`)
«потеряла» `vars/vault.yaml` → `opencode_secrets is undefined` в htpasswd-задаче nginx.
Лечение — абсолютные пути в vars_files temp-плейбуков.

## Уборка

Temp-файлы удалены: `/tmp/opencode/dist-probe/` (плейбуки, роль-ридер, vartest,
логи, бэкапы). Ключевые выводы сохранены в этом отчёте.

## Финал (после решения оператора — полное удаление cameras_site)

Роль `roles/cameras_site/` и её строка в `deploy-gate.yaml` удалены полностью
(design D8); упоминания роли-читателя в комментариях очищены. Повторный прогон 4.2
исходной командой `deploy-gate.yaml --check --limit gate --tags
nginx,node_exporter,cameras_site`: `ok=36 changed=3 unreachable=0 failed=0 skipped=5` —
failed=0. Логи прогонов удалены. Раздел «Вывод» выше — историческая запись
состояния до удаления.