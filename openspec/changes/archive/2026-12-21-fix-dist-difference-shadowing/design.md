# Design

## Context

Мотивация — в proposal.md. Здесь — экспериментально установленная семантика
role defaults (Ansible core 2.21) и матрица резолвинга, определяющие подход.

### D1. Семантика role defaults (проверено ролетестом + temp-плейбуками на gate)

Синтетические роли (A/B/C с коллизирующим top-level ключом) и temp-плейбуки с
**реальными** ролями nginx/node_exporter на gate (`--check --limit gate`, read-only)
показали три правила:

1. **Своя роль видит своё**: задача роли, сама объявляющая ключ, разрешает его в
   значение своих defaults — даже если в плейбуке есть другие роли-владельцы и
   даже при любом порядке (`[A,B]` и `[B,A]`: A видит своё, B видит своё).
2. **Кросс-ролевый читатель видит последнего владельца**: роль, не объявляющая ключ,
   видит значение **последней роли-владельца** в списке ролей плейбука — значением
   целиком, без deep-merge (`[A(nginx-like), B(node_exporter-like), C]`: C видит B-во).
3. **Статический `import_role` пере-применяет defaults в точке импорта**: любой
   `import_role: <роль>` (даже с `tasks_from`, даже tag-отфильтрованный по `--tags`)
   в задачах роли-владельца пере-применяет defaults импортируемой роли после всех
   предыдущих ролей (`[nginx, node_exporter, importer(import nginx), reader]`:
   reader видит nginx-во, а без importer — node_exporter-во).

Следствие: эффективное значение `dist_difference` для кросс-ролевого читателя —
функция **порядка ролей и статических импортов**, а не «декларации».

### D2. Матрица резолвинга на текущих хостах (проверено `--check`)

| Плейбук | Порядок (владельцы) | Кто читает | Effective `dist_difference` | Итог |
|---|---|---|---|---|
| deploy-gate | nginx(31) → node_exporter(34) → cameras_site(48) | cameras_site (читает `.nginx`) | **nginx** — cameras_site статически импортирует nginx (`simple_site`), defaults пере-применены после node_exporter | работает, но **случайно** |
| deploy-gate | тот же плейбук | node_exporter (читает `.node_exporter`) | своё (правило 1) | работает |
| deploy-3dprint/iot/servers | node_exporter → nginx | только владельцы (свои под-ключи) | своё (правило 1) | работает; кросс-читателей нет |
| deploy-linux-workstations | node_exporter | своё | своё | работает |

Коллизий top-level ключей.defaults кроме `packages` (by design, манифест пакетов —
`system/package-manifest`, спасается `set_fact` в контексте своей роли) в репозитории
больше нет (проверено обходом всех `roles/*/defaults/main.yaml`).

### D3. Почему не «чинить порядок ролей»

Правило 3 означает, что корректность на gate держится на внутреннем импорте nginx
внутри cameras_site — это побочный эффект деплоя nginx-сайта, а не спроектированный
механизм. Полагаться на него нельзя: любой рефакторинг импортов/порядка молча
ломает `cameras_site`. Единственный устойчивый ответ — один источник декларации.

## Goals / Non-Goals

**Goals:**

- `dist_difference` объявлен ровно один раз; потребители не меняются; значения
  переезжают дословно (нулевой diff значений).
- Резолвинг независим от порядка ролей и статических импортов.
- Регрессионный тест против повторного дублирования.

**Non-Goals:**

- Не переименовывать под-ключи и не менять структуру значений (это отдельный
  рефакторинг; здесь — только single-source).
- Не трогать коллизию `packages` (by design, защищена механизмом манифеста).
- Не вводить общий guardrail «ни одна роль не объявляет top-level ключ чужой роли»
  (для `packages` потребовался бы whitelist; вынести за скобки — см. Tasks, опц. шаг).

## Decisions

- **D4. Место — `group_vars/all/dist_difference.yaml`** (а не переименование
  под-ключей в defaults): единый источник виден всем ролям нативно, потребители
  не меняются, diff минимален. Альтернатива «rename в `node_exporter_dist`»
  тронула бы 3 задачи node_exporter и не устранила бы класс проблемы (два
  независимых источника одного консёрна).
- **D5. Значения — дословно** из двух defaults (union `nginx` + `node_exporter`);
  никаких изменений map `Ubuntu/Debian/Gentoo`.
- **D6. Проверка (период переделки — только read-only)**:
  - до: temp-проба (роли плейбука + debug-задача) фиксирует зависимость от порядка;
  - после: та же проба на `[nginx, node_exporter, reader]` и на полном списке
    deploy-gate показывает единое консолидованное значение (оба под-ключа);
  - `--check --limit gate --tags nginx,node_exporter,cameras_site` — зелёный до и после;
  - `python3 -m unittest discover -s tests` — зелёный;
  - `ansible-playbook <deploy-*.yaml> --syntax-check` — зелёный.
- **D7. Тест** — в `tests/test_vars_layout.py` (часть 4): `dist_difference` встречается
  ровно в одном файле (group_vars/all), отсутствует в defaults всех ролей; под-ключи
  `nginx.user` и `node_exporter.{user,binary_path}` присутствуют.
- **D8. Удаление cameras_site** (решение оператора при выполнении задачи 4.2): прогон
  `--check --limit gate --tags nginx,node_exporter,cameras_site` падал идентично до и
  после консолидации (`ok=48 changed=4 failed=1`): на gate отсутствуют юниты
  `stream-to-m3u8-*` (проверено read-only), systemd_unit в check-режиме падает на
  «Перезагрузка сервиса» («Could not find the requested service»). Починка этой роли —
  вне области change'а; оператор выбрал полное удаление `roles/cameras_site/` и её
  строки из `deploy-gate.yaml`. Инвариант single-source `dist_difference` от этого не
  зависит: оставшиеся читатели (nginx, node_exporter) читают значение из
  `group_vars/all/dist_difference.yaml`. Записи D1–D3/D6 о cameras_site — исторические
  (на момент планирования роль существовала); утверждение D6 «зелёный до и после» для
  tags с cameras_site не подтвердилось. После удаления 4.2 той же командой: `failed=0`
  (`ok=36 changed=3`).

## Risks / Trade-offs

- **Риск**: если какая-то роль читает `dist_difference` через `hostvars[...]` или
  в контексте, где group_vars/all не виден — невозможно (group_vars/all виден всем
  хостам всегда). Митигация: grep-потребителей в Tasks.
- **Trade-off**: имя `dist_difference` остаётся generic-именем; будущие консёрны могут
  повторить коллизию. Митигация: тест D7 + (опц.) будущий guardrail.

## Migration Plan

Один коммит: новый файл + правка двух defaults + тест. Откат = `git revert`.
Состояние хостов не меняется (значения идентичны); при следующем легальном
деплое nginx/node_exporter/cameras_site поведение побайтово то же.

## Open Questions

(нет — решение оператора: консолидация в group_vars/all, отдельный change.)
