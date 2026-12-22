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

1. **текст предупреждения:** `DEPRECATION WARNING: apt_key has been deprecated. Use deb822_repository instead. This feature will be removed from ansible-core version 2.25.`
   **источник:** `roles/mosquitto/tasks/main.yaml:3:5` (задача «Добавляем ключ репозитория», play `pi-iot` в `deploy-iot.yaml`)
   **дата обнаружения:** 2026-12-22 (прогон `ansible-playbook --syntax-check deploy-iot.yaml`)

2. **текст предупреждения:** `DEPRECATION WARNING: apt_repository has been deprecated. Use deb822_repository instead. This feature will be removed from ansible-core version 2.25.`
   **источник:** `roles/mosquitto/tasks/main.yaml:10:5` (задача «Добавляем репозиторий», play `pi-iot` в `deploy-iot.yaml`)
   **дата обнаружения:** 2026-12-22 (прогон `ansible-playbook --syntax-check deploy-iot.yaml`)

3. **текст предупреждения:** `DEPRECATION WARNING: apt_key has been deprecated. Use deb822_repository instead. This feature will be removed from ansible-core version 2.25.`
   **источник:** `roles/homed/tasks/main.yaml:3:5` (задача «Добавляем ключ репозитория», play `pi-iot` в `deploy-iot.yaml`)
   **дата обнаружения:** 2026-12-22 (прогон `ansible-playbook --syntax-check deploy-iot.yaml`)

4. **текст предупреждения:** `DEPRECATION WARNING: apt_repository has been deprecated. Use deb822_repository instead. This feature will be removed from ansible-core version 2.25.`
   **источник:** `roles/homed/tasks/main.yaml:10:5` (задача «Добавляем репозиторий», play `pi-iot` в `deploy-iot.yaml`)
   **дата обнаружения:** 2026-12-22 (прогон `ansible-playbook --syntax-check deploy-iot.yaml`)

5. **текст предупреждения:** `DEPRECATION WARNING: INJECT_FACTS_AS_VARS default to `True` is deprecated, top-level facts will not be auto injected after the change. This feature will be removed from ansible-core version 2.24.`
   **источник:** `roles/nginx/tasks/simple_proxy.yaml:14:13` (vars `dist:` задачи «Deploying nginx configuration»; include через `simple_proxy` роли `nginx` — play `gate` в `deploy-gate.yaml`, теги prometheus/monitoring)
   **дата обнаружения:** 2026-12-22 (прогон `ansible-playbook deploy-gate.yaml --limit gate --tags prometheus --check --diff`)