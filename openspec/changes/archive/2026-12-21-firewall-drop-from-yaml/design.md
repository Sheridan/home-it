# Design

Мотивация и перечень правок — в proposal.md. Здесь — обоснование выбора подхода
и ключевое эмпирическое свойство, на котором он стоит.

## Context

### D1. Семантика `from_yaml` на нестроковом входе (ansible-core 2.21.3)

Макросы `_addrs_of`/`_group_refs` в `roles/firewall/templates/etc/nftables/sets_common.j2`
на текущем control node (ansible-core 2.21.3) возвращают **нативный Python-список**
(`ns.addrs`/`ns.refs` из `namespace`), а не строковое представление. Фильтр `|from_yaml`
на таком входе не парсит, а **игнорирует** вход и возвращает его как есть — о чём говорит
и текст самого предупреждения:

> The from_yaml filter ignored non-string input of type 'list'. This feature will be
> removed from ansible-core version 2.23.

Следствие: на 2.21.3 связка `макрос → |from_yaml` эквивалентна голому вызову макроса —
`from_yaml` здесь no-op. Удаление фильтра не меняет результат, а убирает
`DEPRECATION WARNING` (246 штук на прогон роли firewall) и готовит шаблон к
ansible-core 2.23, где `from_yaml` на нестроковом входе станет **ошибкой**.

Эмпирически (2.21.3) подтверждено: `|length`, `|sort|list` и truthiness-проверки
(в т.ч. пустой список → `0` → falsy) дают идентичный результат с `from_yaml` и без него.

## Goals / Non-Goals

**Goals:**

- Убрать `DEPRECATION WARNING` про `from_yaml` из вывода прогона роли firewall.
- Подготовить шаблон к ansible-core 2.23 (где фильтр на списке — ошибка).
- Нулевой diff рендеринга: поведение `gate/firewall` не меняется.

**Non-Goals:**

- Не рефакторить макросы `_addrs_of`/`_group_refs` (инвазивно — см. D2).
- Не менять `ansible.cfg` / не глушить deprecations глобально (см. D3).
- Не выкатывать на gate в рамках этого change (отдельный follow-up, см. Migration Plan).

## Decisions

- **D2. Минимальный дифф: убрать `|from_yaml`, а не рефакторить макросы.**
  Альтернатива — передавать mutable `namespace` в макросы и возвращать из них уже
  готовый к рендеру текст (версионно-независимо: результат не зависит от того, парсит
  ли control node список нативно). Отклонено как инвазивное: меняет сигнатуры макросов
  `_addrs_of`/`_group_refs` и ~5 шаблонов-потребителей (`hosts.define.j2`, `hosts.set.j2`,
  `groups.define.j2`, `groups.set.j2`, `nftables.rules.j2`), а выгода лишь в независимости
  от версии core. Принят минимальный дифф (7 строк, один файл) с осознанным связыванием
  с актуальным ansible-core на единственном control node.
- **D3. Не глушить предупреждения `deprecation_warnings=False` в `ansible.cfg`.**
  Отклонено: не устраняет ошибку 2.23 (фильтр останется в шаблоне), а глобально скрывает
  все остальные deprecations, тормозя их выявление (ср. реестр `DEPRECATION.md`,
  правило workflow/llm-operations).
- **D4. Проверка идентичности рендеринга — сравнение `--check --diff` до/после.**
  Бейзлайн-прогон `ansible-playbook deploy-gate.yaml --check --diff --limit gate
  --tags firewall` (read-only, разрешён workflow-правилами) до правки и после; критерии:
  набор TASK и результаты (`ok`/`changed`, diffs) совпадают, `DEPRECATION WARNING` про
  `from_yaml` исчезли, Jinja-ошибок нет. Фактически: `ok=14 changed=0 skipped=4 failed=0`
  в обоих прогонах; полный вывод после фильтрации warning-блоков побайтово идентичен
  (164 = 164 строк).

## Risks / Trade-offs

- **Риск (принят):** на старом ansible-core, где макрос возвращает строку-представление,
  правка молча сломает рендер — `"[]" | length` = 2 (truthy) → ссылки на сгенерированные
  defines не появится; `|sort` отсортирует символы строки, а не элементы. Обоснование:
  control node один и на нём актуальный core (2.21.3); в репо нет пина ansible; откат на
  старый ansible для прогона репозитория не предполагается.
- **Trade-off:** рендер связывается с версией ansible-core control node (нативный возврат
  списков из макросов). Цена — 7 строк диффа вместо инвазивного рефакторинга макросов (D2).

## Migration Plan

Один коммит правки: удаление `|from_yaml` в 7 местах `sets_common.j2` (+ артефакты change).
Состояние хостов не меняется (рендер идентичен). Выкатка на gate — в рамках следующего
штатного прогона роли firewall (check-first + явное разрешение оператора); отдельного
apply этот change не требует. Откат = `git revert`.

## Open Questions

(нет — минимальный дифф выбран осознанно; альтернативы и риск зафиксированы в D2–D4.)