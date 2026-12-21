# Proposal

## Why

При прогоне роли firewall (`ansible-playbook deploy-gate.yaml --check --diff --limit gate --tags firewall`) выдаётся множество предупреждений
`The from_yaml filter ignored non-string input of type 'list'` с дампом каждого значения. Причина: макросы `_addrs_of`/`_group_refs`
в `roles/firewall/templates/etc/nftables/sets_common.j2` на текущем ansible-core (2.21.3, control node) возвращают нативный Python-список,
а шаблон написан под старое поведение (макрос возвращает строку-представление), поэтому результат парсился обратно через `from_yaml`.
Начиная с ansible-core 2.23 `from_yaml` на нестроковом выходе станет ошибкой — текущий паттерн рано или поздно сломается, а сейчас
засоряет вывод каждого прогона.

## What Changes

- Убрать применение фильтра `|from_yaml` в 7 местах `roles/firewall/templates/etc/nftables/sets_common.j2`
  (вызовы `_addrs_of(...)`/`_group_refs(...)`), полагаясь на нативный возврат списков из макросов.
- Поведение рендеринга не меняется: `|length`, `|sort|list` и truthiness-проверки (в т.ч. пустой список → `0` → falsy)
  эмпирически проверены на ansible-core 2.21.3 — результаты идентичны с `from_yaml` и без него.
- Решение по вариантам: выбран минимальный дифф (убрать `from_yaml`) вместо рефакторинга на передачу mutable namespace
  в макросы (версионно-независимый, но инвазивный — менял бы сигнатуры макросов и ~5 шаблонов-потребителей).
  Осознанно принято связывание с control node на актуальном ansible-core.
- Не рассматривается как фикс глушение `deprecation_warnings=False` в `ansible.cfg`: это не устраняет ошибку 2.23
  и глобально скрывает все остальные deprecations.

## Capabilities

### New Capabilities

- Нет.

### Modified Capabilities

- Нет. Поведение `gate/firewall` (v6-множества с учётом `delegate.ipv6`, отсутствие пустых define/set,
  рендер без падения при отсутствии `network`) сохраняется без изменений — правка затрагивает только внутреннюю
  реализацию шаблона. Чистый рефакторинг → в `.openspec.yaml` ставится `skip_specs: true`.

## Impact

- Код: `roles/firewall/templates/etc/nftables/sets_common.j2` — единственный изменяемый файл.
  Макросы используются в `hosts.define.j2`, `hosts.set.j2`, `groups.define.j2`, `groups.set.j2`,
  `nftables.rules.j2` — там правок нет.
- Зависимость: рендер требует ansible-core с нативным возвратом значений из макросов (проверено на 2.21.3;
  минимальная версия не идентифицирована — в репо нет пина ansible). На старом core (макрос → строка) рендер
  молча сломается (`"[]" | length` = 2 → truthy → ссылки на сгенерированные не будет defines; `sort` отсортирует
  символы строки). Риск принят: control node один, на нём актуальный core; откат на старый ansible для прогона
  репозитория не предполагается.
- Тесты: тестов рендера firewall-шаблонов в репо нет; проверка — сравнение рендера до/после и read-only прогон
  `--check --diff` (по правилам workflow: check-first, apply — только с разрешением оператора).