# Home IT — план перевода управления инфраструктурой на LLM

Большие работы, разбитые на независимые шаги. Каждый шаг позже оформляется отдельным
OpenSpec change'ом; шаги связаны зависимостями (см. «Порядок работ»).

## ЖЁСТКОЕ ПРАВИЛО на период переделки: только check, без изменений на хостах

**На хосты изменений НЕ вносить. Разрешена только проверка — `--check`.**

Действует на весь период работ по переделке проекта (шаги #1–#5 и любые change'ы из этого плана):

- любой прогон playbook/модуля — только в режиме `--check` (read-only), **без apply/деплоя**;
- никаких изменений состояния хостов: ни пакетов, ни конфигов, ни сервисов, ни файлов;
- проверка установленности пакетов (`portage_state`) — тоже только в check-режиме;
- ad-hoc обращения к хостам — только read-only (`ping`/`setup`/чтение), без мутаций.

Правило снимается после завершения переделки проекта.

## Целевая картина

Инфраструктурой управляёт LLM: оператор просит → LLM правит repo (плейбуки/шаблоны/переменные)
→ `ansible-playbook --check` → с разрешения оператора точечный деплой (`--limit` + `--tags`).

Разделение ответственности:

- **Пакеты / USE-флаги / keyword / masks / лицензии / репозитории portage / make.conf** — ведёт LLM
  через **mcp-gentoo** (systemd-демон на Gentoo-хостах, порт 1337, bearer-авторизация). Ansible
  пакеты НЕ ставит и portage-конфиг не рендерит.
- **Вся настройка хостов** (конфиги, сервисы, users, сеть, firewall, monitoring) — в Ansible,
  выкатка сначала `--check`.
- **ssh** — только в крайнем случае, если у mcp-gentoo нет подходящего инструмента.
- Проверка «пакет установлен с нужными USE/keyword» — в Ansible (кастомный модуль), видна в
  `--check`, drift роняет прогон (в check и в apply).
- Установка/починка пакетов — LLM через MCP. Ansible-модуль — детектор, MCP — исправитель.

## Ключевые решения

- **Манифест пакетов — в repo, двухуровневый:**
  - `packages` в `defaults` роли — зависимости роли (bind → net-dns/bind и т.п.);
  - `host_packages` в `host_vars/<host>` — мелкие инструменты хоста, не требующие настройки (pydf, nvtop…);
  - `group_packages` в `group_vars/<group>` — инструменты группы (htop…).
  - `host_packages`/`group_packages` по умолчанию — пустые списки (пусто ≠ ошибка).
- **Коллизий нет:** group/host используют отдельные имена (`host_packages`/`group_packages`), а голое
  `packages` живёт только в role defaults (role-local — каждая роль в своих задачах видит свой список).
  Конвенция: group/host **никогда** не определяет голое `packages`.
- **Проверка разделена по видимости:** ролевой `packages` проверяется внутри роли (role-local, на
  старте play.yaml не виден); `host_packages + group_packages` — стартовым шагом play.yaml.
- **make.conf / глобальный USE / portage-конфиг — тоже через MCP**; источник правды для него — repo-манифест.
- **`play.yaml`** — универсальный плейбук (`hosts: any`, область = `--limit` + `--tags`), стартовый
  шаг — проверка `host_packages + group_packages` модуём. Живёт РЯДОМ с текущими 16 `deploy-*.yaml`
  (консолидация — позже, не блокирует).
- **merged_vars** (глобальная vars-переменная-дерево) — сносится инкрементально, по консёрнам.

## Шаги (будущие change'ы)

- [x] **1. `portage_state` — check-модуль**
  - Переработать `library/portage_package.py` (установка) → `portage_state` (read-only проверка):
    installed? (vartree.match); USE собран = требуемый? (aux_get `USE` из vdb против manifest
    `use.enabled/disabled`); версия/keyword та? (aux_get `KEYWORDS` + ожидаемый keyword).
  - `supports_check_mode=True` (выполняется под `--check` нативно), read-only → одинаково в check/apply;
    drift → fail.
  - Возврат: структурированный drift-отчёт (`matches`, `installed`, `version`, `built_use`,
    `use_drift`, `keyword_expected`, `installed_keywords`, `drift[]`, `msg`).
  - Переиспользовать чистые функции (`host_arch`, логика keyword) + паттерн «чистые функции + юнит-тесты».
  - Убрать отмирающее: запись `package.use`/`accept_keywords`, запуск `emerge`, обработку логов emerge.
  - Тесты: `tests/test_portage_state.py`.
  - *Зависит от:* ничего (ядро). *Открывает:* 2, 3.

- [x] **2. `package-manifest` — манифест + play.yaml + миграция**
  - Ввести `host_packages` (host_vars) / `group_packages` (group_vars), по умолчанию `[]`.
  - Ролевой `packages` в defaults (текущий формат записи манифеста).
  - `play.yaml`: `hosts: any`, стартовый шаг — модульная проверка `group_packages + host_packages`
    (пусто → loop на 0 итераций → pass; не-gentoo хосты проходят автоматически); drift → fail.
    Область = `--limit` + `--tags`. Рядом с `deploy-*.yaml`.
  - Check-задачи в ролях: проверка ролевых `packages` тем же модуём (внутри роли).
  - Мигрировать текущие объявления: `merged_vars.portage.packages` и ~30 ролевых `package:` →
    `host_packages`/`group_packages`/ролевой `packages`.
  - Установка/починка пакетов — через mcp-gentoo (LLM), не Ansible.
  - *Зависит от:* 1. *Открывает:* 3, 4 (portage-часть).

- [x] **3. `system/portage` — переписать spec**
  - Снять требования установки пакетов и рендера make.conf (9 требований текущего spec) →
    «portage-конфиг ведёт MCP; repo = манифест; Ansible = проверка установленности».
  - Оставить/адаптировать: проверка USE/keyword (модуль из шага 1).
  - *Зависит от:* 2.

- [ ] **4. `merged-vars-removal` — инкрементальный снос merged_vars**
  - Декомпозиция (120 файлов, 588 вхождений, ~37 консёрнов):
    - (a) механическая: однослойные/role-local → `merged_vars.X` → `X` (minecraft, factorio, telegraf,
      monitoring…);
    - (b) повышение слоя: кросс-ролевые от role-defaults (`tor` читают 3proxy/bind/firewall) →
      group_vars/all или явная передача;
    - (c) кросс-слоёный слив: portage (3 слоя, через шаг 2), hyprland/ly/xorg (defaults+host) →
      расплющить/`combine`;
    - (d) list-merge с сопоставлением по `name`/`mac`/`ifname` (network, firewall, router_paths,
      hard_disks) — отдельно: воспроизвести сопоставление вручную или оставить до отдельного решения.
  - Проверка шагов: `dump-merged-vars.yaml` (effective-значения до/после) + `--check` + тесты.
  - Финал: нулевые потребители → удалить `vars_plugins/merged_vars.py` + spec `inventory/merged-vars`
    + `tests/test_merged_vars.py`.
  - *Зависит от:* 2 (portage первым).

- [ ] **5. `llm-workflow` — правила LLM-workflow**
  - Обновить AGENTS.md + новый spec:
    - MCP-first для пакетов (ssh — только если нет инструмента у mcp-gentoo);
    - check-first (`--check --diff --limit --tags` перед выкаткой);
    - разрешение оператора перед apply;
    - точечный деплой (только затронутые хосты/роли);
    - аудит пакетных операций через session journal mcp-gentoo;
    - запрет править конфиги хоста filesystem-инструментами MCP (`edit_file`/`chmod_path`/…) — только
      repo + Ansible (иначе drift вне контроля).
  - *Зависит от:* осмысленно после 1–2.

## Порядок работ

```
#1 portage_state ──┬──> #2 package_manifest ──┬──> #3 system/portage rewrite
                   │                          │
                   │                          └──> #4 merged_vars_removal (portage первым)
                   └──> #5 llm_workflow (после #1–#2)
```

Рекомендуемый старт: **#1**, сразу за ним **#2** (чтобы получить рабочий end-to-end), затем #3/#4, #5 —
по ситуации.

## Открытые вопросы (решать внутри соответствующих change'ов)

- `homed_zigbee_key` — литерал (~34 символа, не placeholder) в открытом
  `roles/homed/defaults/main.yaml`, похож на настоящий ключ: перенести в `vars/vault.yaml`
  (по образцу существующих записей), в defaults оставить jinja-ссылку. Отдельная мелкая
  правка, не часть merged-vars-removal (роль homed консёрнов merged_vars не потребляет).
- Формат записи манифеста: ввести явное поле `keyword` вместо пары `unstable`/`x86_as_amd64`?
- Аддитивность `group_packages` между несколькими группами хоста: без merged_vars победит одна группа
  по приоритету Ansible (не слияние). Нужно ли сложение?
- `tor`-тип кросс-ролевых: повышение в group_vars/all или явная передача?
- List-merge консёрны (network/firewall/router_paths/hard_disks): воспроизводить сопоставление по
  name/mac/ifname вручную или вынести в отдельное решение?
- Bootstrap нового Gentoo-хоста (`gentoo-install.yaml`): сначала `emerge app-admin/mcp-gentoo` через
  ssh/ansible, затем передача управления MCP.

## После этих работ

- Новый code review всей инфраструктуры → чистка deprecated и прочего по его итогам.
  (Старый `CODE_REVIEW-2026-11-30.md` не используется.)