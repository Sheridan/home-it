# Proposal

## Why

Установка конкретного пакета ролью `portage` сейчас размазана по набору тасков (`install_package.yaml`: нормализация параметров, два `lineinfile` для USE/keywords, затем `community.general.portage`). Из коробки Ansible не умеет управлять строками `/etc/portage/package.use` и `package.accept_keywords` — единственного модуля `community.general.portage` (обёртка над `emerge`) недостаточно. Набор тасков не поддерживает нативный check_mode (костыль `ignore_errors: ansible_check_mode`), а вывод `emerge` при сбое сборки теряется, мешая отладке.

## What Changes

- Новый Python-модуль `library/portage_package.py` в корне репозитория (виден всем ролям и плейбукам по соседнему поиску модулей, как `lookup_plugins/`/`vars_plugins/`): один таск выполняет всё, что сейчас делает `install_package.yaml` — создание каталогов, запись/удаление строки USE, запись/удаление keyword-строки, запуск `emerge` со своей идемпотентной логикой (vdb-запрос, `--newuse --update`, `--pretend` в check_mode, определение изменений по выводу).
- `roles/portage/tasks/install_package.yaml` сжимается до одного таска модуля; контракт `package: {name, unstable, state, use: {enabled, disabled}, x86_as_amd64}` НЕ меняется — ~35 ролей-вызывателей (`include_role: portage, tasks_from: install_package`) правятся не требуют.
- USE-строка атома пишется как дельта к эффективному глобальному USE хоста (`portageq envvar USE`): избыточные с глобальным флаги в `package.use` не дублируются, пустая дельта — строки нет; при недоступном `portageq` — консервативный фолбэк (все флаги явно).
- Логи сбоя `emerge`: stdout/stderr пишутся в `/var/log/portage/ansible/<cat>_<name>.log` (один файл на атом, перезапись при каждом сбое); при любом успешном завершении модуля для атома лог удаляется (включая `state: absent` и «нечего делать»); удаление не влияет на `changed`; модуль фейлится с путём к логу.
- Костыль `ignore_errors: "{{ ansible_check_mode }}"` убирается: модуль поддерживает check_mode нативно.
- Модуль НЕ называется `portage`, чтобы не затенять `community.general.portage`, который продолжит использоваться `portage-update.yaml`.

## Capabilities

### New Capabilities

(нет)

### Modified Capabilities

- `system/portage`: добавляются требования — установка пакета по атому инкапсулирована в модуле `portage_package` с сохранением contract-совместимости структуры `package`; `package.use` хранит только дельту к эффективному USE; идемпотентность и нативный check_mode установки пакета; пер-атомные логи сбоя `emerge` с удалением при успехе.

## Impact

- `library/portage_package.py` — новый файл (модуль_ansible, runs on Gentoo targets, `/usr/bin/python3` уже настроен через `interpreter_python`).
- `roles/portage/tasks/install_package.yaml` — переписывается (7 тасков → 1); `install_ebuild.yaml` вне рамок изменения.
- Вызывающие роли, group_vars/host_vars со структурами пакетов — без изменений.
- Новые каталоги на хостах: `/var/log/portage/ansible/`; тесты: `tests/` (unittest) на чистые функции генерации строк и политики логов.
- `openspec/specs/system/portage/spec.md` — после архивации получит новые требования из дельты.
