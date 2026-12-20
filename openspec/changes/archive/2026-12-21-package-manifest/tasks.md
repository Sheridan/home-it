# Tasks

> Жёсткое правило периода переделки: все прогоны на хосты — только `--check`/read-only с
> `--limit` (AGENTS.md, TODO.md). Задач apply/деплой в change'е нет намеренно; drift,
> обнаруженный верификацией, докладывается пользователю и не «догоняется» деплоем.

## 1. Фундамент: shared check, play.yaml, страж формата

- [x] 1.1 Baseline golden-дампа merged_vars: `ansible-playbook dump-merged-vars.yaml -e out_prefix=before` (read-only, delegate на localhost); убедиться, что файлы `/tmp/opencode/merged-vars-before-*.json` созданы (недоступные хосты из списка плейбука — зафиксировать, дальше сравнивать один и тот же набор)
- [x] 1.2 Создать `roles/portage/tasks/check_packages.yaml`: loop по `packages_to_check` → модуль `portage_state` с mapping записи (`name`, `state | default('present')`, `use.enabled`→`use_enabled`, `use.disabled`→`use_disabled`, `unstable`, `x86_as_amd64` — как в удаляемом `install_package.yaml`) + `assert` по `.matches` с `fail_msg` из отчёта; verify: `python3 -c "import yaml; yaml.safe_load(open('roles/portage/tasks/check_packages.yaml'))"` без ошибок
- [x] 1.3 Создать `play.yaml` в корне (рядом с deploy-*.yaml): `hosts: all` (в плане/первоначальном дизайне было `any` — невалидный паттерн Ansible, не матчит хостов; исправлено на `all`), без `vars_files`, gather_facts по умолчанию; шапка-комментарий (область = `--limit` + `--tags`; период переделки — только `--check`); стартовый шаг — `include_role: {name: portage, tasks_from: check_packages}` с `packages_to_check: "{{ (group_packages | default([])) + (host_packages | default([])) }}"`, `when: ansible_os_family == 'Gentoo'`, `tags: [packages]`; verify: `ansible-playbook play.yaml --syntax-check` и `ansible-playbook play.yaml --check --limit spc` — стартовый шаг выполнен, пустые списки → pass (0 итераций)
- [x] 1.4 Создать `tests/test_package_manifest.py` — страж формата записей манифеста (D2): обход `roles/*/defaults/main.yaml` (голый top-level `packages`) + `host_vars/`/`group_vars/` (`host_packages`/`group_packages`; не-/vault-файлы пропускать): `name` по regex `^[^/]+/[^/]+$`, допустимые ключи записи `{name, state, use, unstable, x86_as_amd64}`, `state ∈ {present, absent}`, `use.enabled/disabled` — списки строк; verify: `python3 -m unittest tests.test_package_manifest -v` — зелёный на текущем состоянии repo (записей пока мало, тест валидирует механизм)

## 2. Роль portage + переподключение потребителей (одним шагом)

- [x] 2.1 Перенести 8 записей из `portage.packages` (`roles/portage/defaults/main.yaml`) в голый top-level `packages:` того же файла (включая `{name: app-portage/layman, state: absent}`); удалить цикл установки (`merged_vars.portage.packages` → `install_package`) из `roles/portage/tasks/main.yaml`, заменив на include `check_packages` с `packages_to_check: "{{ packages }}"` и `tags: [packages]`; verify: `python3 -m unittest tests.test_package_manifest -v` зелёный (8 записей валидны) и `ansible-playbook deploy-gate.yaml --check --limit gate --tags portage` доходит до задачи проверки (pass либо drift-отчёт с msg — корректное поведение модуля; запись make.conf и прочего не производится)
- [x] 2.2 Удалить `roles/packages/tasks/gentoo.yaml` и Gentoo-ветку из `roles/packages/tasks/main.yaml` (Windows-ветку и тег `packages` сохранить); убрать `- { role: packages, tags: packages }` из `deploy-gate.yaml`, `deploy-linux-servers.yaml`, `deploy-linux-workstations.yaml`; verify: `grep -rn "role: packages" deploy-*.yaml` пусто (остались только deploy-windows-hosts.yaml — сохранён по D7 — и закомментированная строка в deploy-iot.yaml, вне области задачи); `ansible-playbook deploy-windows-hosts.yaml --syntax-check` проходит; `grep -rn "merged_vars.portage.packages" roles/` пусто
- [x] 2.3 Мигрировать 13 «полезных пакетов» из `roles/packages/defaults/main.yaml` (второй источник union'а `merged_vars.portage.packages`, осиротевший после 2.2) в `group_packages` файла `group_vars/gentoo.yaml` (решение D9, согласовано с оператором); блок `portage:` из defaults роли удалить (`windows:` сохранить); verify: `python3 -m unittest tests.test_package_manifest -v` зелёный (13 записей валидны) и `ansible-inventory --host gate` → `group_packages`: 13 записей

## 3. Пилот: три роли

- [x] 3.1 Мигрировать `htop`: `packages: [{name: sys-process/htop}]` в `roles/htop/defaults/main.yaml` (создан); `roles/htop/tasks/Gentoo/packages.yaml` → set_fact `packages_to_check: "{{ packages }}"` + include `check_packages` (механика D4 — исправленная, see design); verify: `ansible-playbook deploy-gate.yaml --check --limit gate --tags htop` — проверка `sys-process/htop` выполнена, pass
- [x] 3.2 Мигрировать `bind`: `packages: [{name: net-dns/bind, use: {enabled: [dlz, geoip, json, xml]}}]` в defaults; задача установки в `roles/bind/tasks/main.yaml` → set_fact + include `check_packages`; verify: `ansible-playbook deploy-gate.yaml --check --limit gate --tags bind` — проверка `net-dns/bind` выполнена; ОБНАРУЖЕН drift на gate (собран без USE dlz, json) — корректное поведение детектора, доложено пользователю, починка только через mcp-gentoo с его разрешения
- [x] 3.3 Мигрировать `telegraf`: `packages: [{name: net-analyzer/telegraf, unstable: yes, x86_as_amd64: yes}]` в defaults; `roles/telegraf/tasks/Gentoo/packages.yaml` → set_fact + include `check_packages`; verify: `ansible-playbook deploy-linux-workstations.yaml --check --limit spc --tags telegraf` — проверка `net-analyzer/telegraf` (keyword-ожидание ~amd64 на x86) выполнена, pass

## 4. Масс-миграция (~36 ролей, коммит на батч)

Для каждого батча: перенос записей (inline `package:` или loop-список) из tasks в голый
`packages:` defaults роли (создать `defaults/main.yaml`, если его нет; существующие top-level
ключи не трогать), замену задачи установки на вызов по механике D4 (исправленной):
`set_fact: packages_to_check: "{{ packages }}"` (в контексте роли!) + include
`check_packages` (сохранить тег `packages`, структуру per-distribution файлов,
`when`-условия); verify по батчу:
`grep -rn "install_package" roles/<батч>` пусто + `python3 -m unittest tests.test_package_manifest -v` зелёный + один точечный `--check --limit <gentoo-хост> --tags <роль из батча>` доходит до проверки пакетов

- [x] 4.1 Батч A (9): sudoers, apcupsd, pppoe, prometheus, gps, nginx, fail2ban, letsencrypt, smartctl
- [x] 4.2 Батч B (8): clamav, firewall, xorg, pulseaudio, bluetooth, ntpd, dhcp, 3proxy
- [x] 4.3 Батч C (8): tor, video (loop-списки nvidia/nouveau), mariadb, minecraft, boinc, grafana, observer, awesome
- [x] 4.4 Батч D (8): sshd, node_exporter, logrotate, zsh, flameshot, smartctl_exporter, nftables_exporter, mikrotik_exporter
- [x] 4.5 Батч E (3): bind_exporter, video_processing, hyprland (запись `hy3.package` → голый `packages`; остальные поля `hy3` не трогать); после батча: `grep -rn "install_package\|portage_package" roles/ --include="*.yaml"` пусто (кроме `roles/portage/tasks/install_package.yaml`, удаляемого в шаге 5)

## 5. Снос установщика

- [x] 5.1 Удалить `library/portage_package.py`, `tests/test_portage_package.py`, `roles/portage/tasks/install_package.yaml` и осевшие `library/__pycache__/portage_package*`; verify: `grep -rn "portage_package\|install_package" roles/ *.yaml library/ --include="*.yaml"` пусто и `python3 -m unittest discover -s tests -v` зелёный (остались test_portage_state, test_merged_vars, test_package_manifest, test_secret_policy)

## 6. Финальная верификация (только read-only)

- [x] 6.1 `python3 -m unittest discover -s tests -v` — все тесты зелёные
- [x] 6.2 `ansible-playbook play.yaml --check --limit spc` и `--limit gate` — стартовый шаг выполняется (пустые host/group-списки → pass; drift → fail с отчётом — доложить пользователю, починка только через mcp-gentoo с его разрешения). РЕЗУЛЬТАТ: spc — drift `net-dns/bind-tools` (не установлен); gate — drift `sys-apps/i2c-tools` (не установлен); доложено пользователю
- [x] 6.3 Точечный полный прогон мигрированных ролей: `ansible-playbook deploy-gate.yaml --check --limit gate` (один хост, check-only) — все роли play проходят стадию проверок пакетов без ошибок ansible (drift-отчёты — предмет пользователю, не дефект change'а). РЕЗУЛЬТАТ: полный прогон остановлен на СУЩЕСТВУЮЩЕЙ ошибке git-задачи zsh («Клонируем oh-my-zsh», UTF8/surrogates — не связана с миграцией; check-пакеты zsh при этом прошли); coverage-прогон `--tags packages --skip-tags zsh,bind,bind_exporter`: ok=44, failed=0 (все остальные роли — без ошибок и drift); `--tags video`: drift `sys-firmware/nvidia-firmware` (установлен ~amd64, манифест ждёт amd64); известные drift: bind (USE dlz/json), bind_exporter (keyword amd64 vs ~amd64) — доложены пользователю
- [x] 6.4 Golden-сравнение: `ansible-playbook dump-merged-vars.yaml -e out_prefix=after` и diff before/after по тем же хостам — ожидаемый и единственный diff: исчезновение `portage.packages`, появление union `merged_vars.packages` (+ warning'и плагина в выводе прогонов, D1); остальные ключи не изменились

## Workflow follow-up

- Отметить шаг #2 выполненным в `TODO.md` после apply и верификации.
- Следующий change по зависимостям плана — #3 `system/portage rewrite` (снятие требований
  установки/рендера make.conf, адаптация spec под детектор-модель); он же закрывает временный
  разрыв spec/код, зафиксированный в proposal Impact.
- Архивировать change после review; жёсткое правило check-only продолжает действовать до
  завершения шагов #1–#5.