# Tasks

Ограничение оператора: никаких мутаций хостов — верификация только `--check --diff`
(read-only). Apply/выкатка не выполняется.

## 1. Замена ссылок на top-level факты

- [x] 1.1 Захватить baseline прогонов до правок: `ansible-playbook deploy-gate.yaml --limit gate --tags bind --check --diff --skip-tags packages`, `--tags prometheus`, `--tags node_exporter,telegraf` и `ansible-playbook deploy-linux-workstations.yaml --limit spc --tags wayland,htop,ntp,zsh,sshd,logrotate --check --diff`; сохранить вывод (сводки ok/changed/skipped + diff) для сравнения после правок. Недоступные хосты зафиксировать в отчёте.
- [x] 1.2 Заменить `{{ ansible_distribution }}` на `{{ ansible_facts['distribution'] }}` в строке `include_tasks` 14 ролей: nginx, sshd, zsh, htop, ntp, telegraf, node_exporter, logrotate, wayland, hyprland, kitty, ly, pipewire, flameshot (`roles/<роль>/tasks/main.yaml`). Проверка: `grep -rn "ansible_distribution" roles/*/tasks/main.yaml` пуст.
- [x] 1.3 Роль nginx: `tasks/main.yaml` (7 ссылок), `tasks/simple_proxy.yaml:14` (запись реестра №1 — fallback `default(ansible_distribution)` → `default(ansible_facts['distribution'])`, доступ `hostvars[...].ansible_facts.distribution` не трогать), `tasks/simple_site.yaml` (3), `tasks/status.yaml` (2), `templates/etc/nginx/nginx.conf.j2` (1). Проверка: `grep -rn "ansible_distribution" roles/nginx/` пуст.
- [x] 1.4 Роль node_exporter (`tasks/main.yaml`, 6 ссылок) и bind (`templates/etc/bind/pri/domain.local.zone.j2:8` — запись реестра №2, `domain.external.zone.j2:8`): `ansible_date_time.epoch` → `ansible_facts['date_time']['epoch']`. Проверка: `grep -rn "ansible_distribution\|ansible_date_time" roles/node_exporter/ roles/bind/` пуст.
- [x] 1.5 Остальные файлы: `play.yaml:26` и `roles/packages/tasks/main.yaml:4` (`ansible_os_family` → `ansible_facts['os_family']`), `templates/default/etc/banner.j2` (`ansible_date_time.date/.time`, `ansible_env['SSH_CLIENT']` → `ansible_facts[...]`; цепочка `handlers/motd*.yaml` осиротела — правим для согласованности), `roles/windows_tune/tasks/main.yaml:4` (`ansible_memtotal_mb`), `roles/telegraf/tasks/Ubuntu/packages.yaml:10` и `roles/telegraf/tasks/Debian/packages.yaml:10` (`ansible_lsb.codename` → `ansible_facts['lsb']['codename']`). Проверка: grep по этим файлам пуст.
- [x] 1.6 Финальный grep-скан репозитория: активных ссылок на top-level факты вне `legacy/roles/` и комментариев не осталось. Проверка: вывод broad-grep (паттерн из proposal) содержит только `legacy/`, закомментированные строки и не-фактовые переменные (`ansible_check_mode`, `ansible_role_name`, connection-vars).

## 2. Верификация (только --check, без apply)

- [x] 2.1 Повторить baseline-прогон `deploy-gate.yaml --limit gate --tags bind --check --diff --skip-tags packages` (сценарий записи реестра №2). Проверка: в выводе нет `DEPRECATION WARNING`, нет ошибок undefined, сводка ok/changed/skipped и diff совпадают с baseline из 1.1.
- [x] 2.2 Повторить `deploy-gate.yaml --limit gate --tags prometheus --check --diff` (сценарий записи реестра №1) и `--tags node_exporter,telegraf`. Проверка: те же критерии, что в 2.1.
- [x] 2.3 Повторить `deploy-linux-workstations.yaml --limit spc --tags wayland,htop,ntp,zsh,sshd,logrotate --check --diff`. Проверка: те же критерии, что в 2.1.
- [x] 2.4 `roles/windows_tune` и `roles/telegraf/tasks/{Ubuntu,Debian}`: попробовать `ansible-playbook deploy-windows-hosts.yaml --limit elena-notebook --tags windows_tune --check --diff`; если хост недоступен (вероятно) — зафиксировать это в отчёте и ограничиться grep-проверками 1.5/1.6. Проверка: прогон выполнен либо недоступность задокументирована.

## 3. Реестр и завершение

- [x] 3.1 `DEPRECATION.md`: записи 1–2 перевести в пометку «починено change'ом `fix-top-level-fact-refs`» (по образцу существующей пометки про `from_yaml` / `firewall-drop-from-yaml`). Проверка: записи 1–2 больше не висят как открытые, пометка на месте.
- [x] 3.2 `openspec validate fix-top-level-fact-refs` проходит без ошибок. Проверка: команда возвращает успех.

## Workflow follow-up

- Apply/выкатка на хосты не входит в change (ограничение оператора); при необходимости — отдельный шаг с явным разрешением оператора по правилам `workflow/llm-operations`.
- Опциональный последующий change: явный `INJECT_FACTS_AS_VARS = false` в `ansible.cfg` (только после этого change'а).
- Заархивировать change после выполнения ревью-требований проекта.