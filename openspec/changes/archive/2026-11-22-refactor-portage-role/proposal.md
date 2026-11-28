# Proposal

## Why

Роль `portage` устарела и расходится с реальным состоянием gentoo-хостов: в `defaults` «активные» python-таргеты `python3_7` (реально собраны `python3_12/13/14`, см. `/var/db/pkg/*/*/USE`), при этом сами строки `PYTHON_TARGETS`/`PYTHON_SINGLE_TARGET` в шаблоне `make.conf` закомментированы (данные-зомби); в списке пакетов числится `app-portage/layman` (в дереве его больше нет — роль падает на «Packages not installed»), тогда как оверлеи хостов давно живут на `app-eselect/eselect-repository`; USE-состояние wayland-хостов (spc: 42 пакета с `+wayland`, 0 с `x11`) и пути портижа на `/storage/ceph/gentoo` нигде в репозитории не отражены и правились руками в `make.conf` — из-за этого деплой роли периодически затирает ручные правки (инцидент 2026-11-22).

## What Changes

- Реанимировать python-таргеты: раскомментировать/рендерить `PYTHON_TARGETS` и `PYTHON_SINGLE_TARGET` из переменных роли; значения по умолчанию и для spc — современные (`python3_12`/`python3_13`/`python3_14`, single `python3_13`); зафиксировать, что смена таргетов НЕ запускаетworld-ребилд автоматически (только `emerge --noreplace --update` точечно, как сейчас).
- Удалить layman: пакет из `portage.packages`, `stat` layman.conf и блок `source /var/lib/layman/make.conf` из шаблона; в `packages` добавить `app-eselect/eselect-repository`; существующие ручные `repos.conf`-файлы хостов (`eselect-repo.conf`, `gentoo.conf` с `location=/storage/ceph/gentoo/portage`) роль не трогает.
- Wayland: в `host_vars/spc/portage.yaml` — блок USE `wayland: [wayland]` и отключение x11-наследия (`-x11` в disabled-блоке) для wayland-хостов; остальные gentoo-хосты (wpc, eee-linux, gate) остаются с текущим набором.
- Почистить мёртвые данные: закомментированные/неиспользуемые переменные и строки шаблона `ruby25/ruby26`, `php5-6/php7`, dotnet `net45/net40`.
- Зафиксировать в данных роли пути spc: `portdir`/`distdir` на `/storage/ceph/gentoo/{portage,distfiles}` (уже в host_vars — сделать обязательной частью конфигурации хоста, не «ручной правкой»).
- Устранить причину ручных правок: всё, что хосты имели в `make.conf` вручную, выразить переменными роли (пути, wayland, python), чтобы файл снова стал полностью managed.

## Capabilities

### New Capabilities
- `system/portage`: управление конфигурацией portage/gentoo-хостов (make.conf, таргеты USE/python, репозитории и пакеты) из репозитория — предсказуемо, без ручных правок `make.conf`.

### Modified Capabilities
<!-- существующие спеки не меняются -->

## Impact

- Роли: `roles/portage` (defaults, tasks/main.yaml, tasks/prepare_portage.yaml, templates/etc/portage/make.conf.j2), `host_vars/spc/portage.yaml`, возможно `group_vars/gentoo.yaml`.
- Хосты: gentoo-группа (`gate`, `spc`, `wpc`, `eee-linux`) — только через точечные прогоны `--limit <хост> --tags portage` (правило AGENTS.md).
- Риск: раскомментирование `PYTHON_TARGETS` меняет USE-окружение всех python-пакетов; первый прогон изменит `make.conf`, но ребилд world не запускается — перестройка только по мере плановых `emerge -uDU --newuse` (осознанно, пользователем).
- Ничего не деплоется без явного запуска; `make.conf` остаётся fully-managed (шапка «Editing is useless»).
