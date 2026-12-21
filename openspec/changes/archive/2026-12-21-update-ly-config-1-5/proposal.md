# Proposal

## Why

На spc ly обновился до 1.5.0 (guru overlay, 2026-12-19) и сменил формат конфига:
32-bit цвета `0xSSRRGGBB` вместо кодов 0–8, `bigclock` bool → enum `none/en/fa`,
система углов `corner_*` вместо `hide_key_hints`, удалены `load`/`save`,
`shutdown_cmd`/`restart_cmd`, `sleep_key`/`sleep_cmd`, `console_dev`, `wayland_cmd`
и другие опции старого формата. Шаблон и переменные роли `ly` остались в старом
формате: прогон роли затрёт вручную смерженный production-конфиг на spc
(смержен 2026-12-19 поверх дефолтов ly 1.5.0) устаревшим. Актуальный
production-конфиг сейчас живёт только на хосте — его нужно забрать в роль.

## What Changes

- **BREAKING** (интерфейс роли): переписать
  `roles/ly/templates/etc/ly/config.ini.j2` как точную зеркальную копию
  production-конфига ly 1.5.0 — структура и комментарии дефолтного конфига пакета (с путями,
  подменёнными ebuild'ом: `/usr`, `/etc`), пользовательские значения через
  переменные `ly.config.*`, инфраструктурные значения литералами.
- Обновить дерево переменных `roles/ly/defaults/main.yaml` и
  `host_vars/spc/ly.yaml`:
    - убрать удалённые ключи: `load`, `save`, `hide_key_hints`, `sleep_key`,
      `sleep_cmd`, `shutdown_cmd`, `restart_cmd`;
    - `bigclock: true` → `bigclock: en` (enum);
    - цвета `bg: 0`, `fg: 3`, `border_fg: 3` → `0x00000000`, `0x0000FF00`,
      `0x0000FF00` (32-bit формат);
    - добавить `corner_top_left` и остальные `corner_*`, `full_color`.
- Заменить в шаблоне комментарий-заголовок production-конфига
  («Merged 2026-12-19 … user values preserved…», реликвия ручного слияния)
  на заметку «файл управляется ролью ly». Первый apply даст однострочный diff
  на spc, далее — идемпотентно.
- Дельта спеки `workstation/ly`: сценарий валидности конфига «для ly 1.4.x»
  → «для ly 1.5.x»; в требовании про runtime-состояние убрать `wsetup.sh` /
  `xsetup.sh` (в ly 1.5.0 таких скриптов пакета нет — установлены только
  `setup.sh` и `startup.sh`).

## Capabilities

### New Capabilities

(нет)

### Modified Capabilities

- `workstation/ly`:
    - требование «Конфигурация /etc/ly/config.ini из переменных» — конфиг
      роли теперь формата ly 1.5.x (сценарий «Дефолты роли»: валидность
      1.4.x → 1.5.x; источник значений spc — production-конфиг хоста);
    - требование «Runtime-состояние ly не управляется» — актуализирован
      список скриптов пакета (`wsetup.sh`, `xsetup.sh` удалены из ly 1.5.0).

## Impact

- Код: `roles/ly/templates/etc/ly/config.ini.j2`, `roles/ly/defaults/main.yaml`,
  `host_vars/spc/ly.yaml`.
- Спека: `workstation/ly` (дельта в этом change).
- Хост spc: при apply `/etc/ly/config.ini` перезапишется шаблоном роли;
  ожидаемый diff относительно текущего production-конфига — только
  комментарий-заголовок. Задачи systemd (`ly@tty11` enabled, `getty@tty11`
  disabled) не меняются.
- Пакеты: без изменений — `x11-misc/ly` 1.5.0 уже установлен, манифест
  `packages` роли не трогается.
- Вне области: пиннинг версии ly в манифесте пакетов (формат
  `system/package-manifest` версии не поддерживает) — отдельный change при
  необходимости.