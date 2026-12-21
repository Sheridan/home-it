# Proposal

## Why

Консёрн `dist_difference` (distro-зависимые пользователи/пути сервисов) объявлен
**в defaults двух ролей** с одним top-level ключом и разными под-ключами:

- `roles/nginx/defaults/main.yaml`: `dist_difference.nginx.user.{Ubuntu,Gentoo,Debian}`;
- `roles/node_exporter/defaults/main.yaml`: `dist_difference.node_exporter.{user,binary_path}.{...}`.

Это единственная коллизия top-level ключей.defaults кроме `packages` (39 ролей, by design —
манифест пакетов, см. `system/package-manifest`). Пока жил vars-плагин `merged_vars`, коллизия
маскировалась deep-merge'ем плагина; после его сноса (change `merged-vars-removal`, задача 2.6
отложена по guardrail'у) — эффективное значение `dist_difference` для кросс-ролевых читателей
зависит от порядка ролей и статических `import_role` (экспериментально проверено — design.md D1):

- читатель-роль, сама не объявляющая ключ, видит значение **последней роли-владельца** в плейбуке;
- статический `import_role: <роль>` пере-применяет defaults импортирующей роли в точке импорта.

Сейчас ни один хост не сломан, но резолвинг **случайно-корректен и хрупок**: на gate
`cameras_site` (читает `dist_difference.nginx.user`) работает лишь потому, что внутри себя
статически импортирует `nginx` (`tasks_from: simple_site`), и defaults nginx пере-применяются
после node_exporter; на 3dprint/iot/servers кросс-ролевых читателей нет вовсе. Любая
перестановка ролей, новый читатель или изменение импортов ломает резолвинг без видимых причин.
Это прямое нарушение принципа single-source, ради которого сносился `merged_vars`.

## What Changes

- **Консолидация в один источник**: новый `group_vars/all/dist_difference.yaml` — объединение
  обоих поддеревьев дословно (`dist_difference.nginx.*` + `dist_difference.node_exporter.*`).
- **Удаление дублей**: блок `dist_difference` убирается из `roles/nginx/defaults/main.yaml` и
  `roles/node_exporter/defaults/main.yaml` (роли сохраняют только `packages`-манифесты и свои
  ролевые деревья).
- **Потребители не меняются**: `dist_difference.nginx.user[...]` (nginx) и
  `dist_difference.node_exporter.user/binary_path[...]` (node_exporter) читают нативную
  переменную — теперь одноголосную, независимую от порядка ролей и импортов.
- **Удаление cameras_site** (решение оператора в ходе выполнения, design D8): роль
  `roles/cameras_site/` и её строка в `deploy-gate.yaml` удалены — `--check`-прогон
  с tags cameras_site падал на существовавшей до change'а проблеме (на gate нет
  юнитов `stream-to-m3u8-*`), починка ролей в область change'а не входила.
- **Регрессионный тест**: структурная проверка в `tests/test_vars_layout.py` —
  `dist_difference` объявлен ровно один раз (group_vars/all), не объявляется ни в defaults
  одной из ролей; под-ключи `nginx`/`node_exporter` на месте.

Закрывает отложенную задачу 2.6 change'а `merged-vars-removal` (дедупликация `dist_difference`).

## Impact

- Affected specs: новая capability `system/dist-difference` (инвариант single-source и
  структуры переменной).
- Affected code: `group_vars/all/dist_difference.yaml` (новый), `roles/nginx/defaults/main.yaml`,
  `roles/node_exporter/defaults/main.yaml`, `tests/test_vars_layout.py`,
  `roles/cameras_site/` (удалена), `deploy-gate.yaml` (убрана строка роли cameras_site).
- Поведение хостов не меняется (значения переезжают дословно); риск — только регрессия
  области видимости, которую снимает единый источник. Период переделки: проверка только
  `--check`/read-only.
