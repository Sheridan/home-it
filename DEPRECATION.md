# DEPRECATION.md — реестр DEPRECATION WARNING

Реестр мест, где код устарел: обнаруженные `DEPRECATION WARNING` в выводе прогонов ansible
(check или apply). Правило только перехватывает устаревшие места: починка выполняется отдельными
change'ами по записям реестра (по образцу `firewall-drop-from-yaml`).

Канонический spec: `workflow/llm-operations` (`openspec/specs/workflow/llm-operations/spec.md`).

## Формат записи

Каждая запись содержит:

- **текст предупреждения** — `DEPRECATION WARNING` в том виде, в каком он попал в вывод прогона;
- **источник** — плейбук/роль/задача или файл шаблона;
- **дата обнаружения** — ГГГГ-ММ-ДД.

Дедупликация: не дублировать запись с тем же текстом предупреждения и тем же источником.

## Записи

(Известное устаревшее место `from_yaml` в роли firewall уже починено change'ом
`firewall-drop-from-yaml`.)

(Места `DEPRECATION WARNING: INJECT_FACTS_AS_VARS default to `True` is deprecated, top-level facts
will not be auto injected after the change. This feature will be removed from ansible-core version
2.24.` — `roles/nginx/tasks/simple_proxy.yaml:14:13` (обнаружено 2026-12-22) и
`roles/bind/templates/etc/bind/pri/domain.local.zone.j2` (обнаружено 2026-12-22), а также
`roles/node_exporter/tasks/main.yaml:9,10,16,37` (обнаружены 2026-12-23, прогон
`ansible-playbook deploy-gate.yaml --limit gate --tags node_exporter,telegraf --check --diff`) —
починены change'ом `fix-top-level-fact-refs`: активные ссылки на top-level факты во всём репозитории
заменены на namespaced-доступ `ansible_facts[...]`.)
