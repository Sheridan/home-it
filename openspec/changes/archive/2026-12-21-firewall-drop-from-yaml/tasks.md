# Tasks

## Бейзлайн рендеринга (до правки)

- [x] 1.1 Сохранить read-only прогон `ansible-playbook deploy-gate.yaml --check --diff --limit gate --tags firewall` в файл-бейзлайн (apply не выполняется; по workflow-правилам check-first это разрешённый read-only прогон). Проверка: файл существует, содержит TASK-строки роли firewall и текущие `DEPRECATION WARNING` про `from_yaml`.

## Правка шаблона

- [x] 2.1 Убрать применение `|from_yaml` в 7 местах `roles/firewall/templates/etc/nftables/sets_common.j2` — у всех вызовов макросов `_addrs_of(...)` и `_group_refs(...)` (в текущей нумерации строк 18, 25, 28, 31, 39, 48, 56); остальной синтаксис шаблонов и макросов не менять. Проверка: `grep -n "from_yaml" roles/firewall/templates/etc/nftables/sets_common.j2` не возвращает строк.

## Проверка идентичности рендеринга

- [x] 3.1 Повторить прогон из 1.1 после правки и сравнить вывод с бейзлайном. Проверка: в новом выводе нет `DEPRECATION WARNING` про `from_yaml`; набор TASK и результаты (`ok`/`changed`, diff) совпадают с бейзлайном; ошибок рендеринга (Jinja) нет.

## Workflow follow-up

- Выкатка исправленного шаблона на gate выполняется в рамках следующего штатного прогона роли firewall — только после check-first и с явным разрешением оператора (отдельного apply это change не требует).