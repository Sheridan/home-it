# Design

## Context

Сейчас hy3 ставится ролью per-user: `tasks/hy3_user.yaml` читает `hyprpm list`, при необходимости делает `hyprpm add/enable` (требуется запущенная сессия Hyprland через `HYPRLAND_INSTANCE_SIGNATURE`), а `hyprland.lua.j2` грузит собранный `.so` по `hyprland.hy3.so_path`, зависящему от `i_user`. `tasks/check.yaml` при включённом hy3 требует тулчейн сборки (`git, cmake, g++, pkg-config`). Эбилд `hyprland-plugin/hy3-9999` (hyproverlay) через hyprpm-eclass резолвит коммит hy3 под установленную Hyprland при сборке в портидже и ставит результат в `/usr/lib/hyprland-plugins/libhy3.so` (имя файла сохраняется `libhy3.so`). Механизм установки пакетов в репозитории уже есть: `include_role: {name: portage, tasks_from: install_package}` с `package: {name, unstable, use}` (clamav, awesome, bind_exporter и др.). Мотивация — в proposal.md (Why).

## Goals / Non-Goals

**Goals:**
- hy3 ставится как системный пакет одним каноническим для репозитория способом, идемпотентно и совместимо с `--check`.
- Путь плагина в конфиге статичен и не зависит от пользователя.

**Non-Goals:**
- Управление hyprpm-кэшем/реестром (`/var/cache/hyprpm/<user>`) — удалён вручную на spc, роль его не создаёт и не чистит.
- Автоматическая пересборка hy3 при апгрейде Hyprland (в эбилде нет зависимости от hyprland; portage её не сделает) — документируется правилом.
- Изменение содержимого `layout.hy3.lua`, биндов, темы.

## Decisions

- **Установка через `include_role: portage / tasks_from: install_package`** с `package: {name: hyprland-plugin/hy3, unstable: yes}` в новом шаге `tasks/main.yaml` (или `check.yaml` после проверок), `when: merged_vars.hyprland.hy3.enabled | bool`, до `user_part.yaml`. Альтернатива — собственный `portage_package`-вызов в роли: отвергнута, дублирует общий таск.
- **`so_path: /usr/lib/hyprland-plugins/libhy3.so`** — статичный путь (именно `libhy3.so`, как ставит `hyprpm_doplugin`); переменная перестаёт зависеть от `i_user`, `hyprland.hy3.url` и `required_binaries` удаляются из defaults. Альтернатива — оставить `hy3.so` и переименовывать файл: хрупче, расходится с пак-менеджером.
- **Проверка вместо тулчейна**: в `check.yaml` при включённом hy3 — проверка, что `.so` по `so_path` существует ПОСЛЕ шага установки пакета (шаг установки уже упадёт при недоступном оверлее/пакете, `stat` страхует от «пакет есть, файла нет»). Ошибку отсутствия оверлей-репозитория даёт сам emerge; отдельную проверку `repos.conf` не добавляем — `system/portage` отвечает за репозитории.
- **README роли**: фиксировать правило «world с Hyprland → `emerge -1 hyprland-plugin/hy3`» (риск описан ниже), а также что hy3 теперь системный пакет и hyprpm-реестр пользователей не используется.

## Risks / Trade-offs

- [Эбилд не зависит от hyprland: после world-апгрейда Hyprland старый `libhy3.so` снова даст undefined symbol] → правило пересборки в README; роль при следующем прогоне не чинит это автоматически — осознанный отказ от эвристики «свежести .so» (ненадёжна без ABI-инспекции).
- [live-пакет 9999 собирается из master, зарезолвленного на версию hyprland; патч-релизы hyprland между тегами hy3 могут рассинхронизироваться] → hyprpm-eclass поддерживает пины коммита (`HYPRPM_OVERRIDE_PLUGIN_HY3_COMMIT`); при поломке — пин в `/etc/portage` через роль `portage`, вне объёма этой правки.
- [Хосты группы `workstations_wayland` без hyproverlay] → установка пакета упадёт явной ошибкой portage до деплоя конфигов; на spc оверлей подключен.

## Migration Plan

1. Применить роль к spc: `ansible-playbook deploy-linux-workstations.yaml --limit spc --tags hyprland` (установит пакет — уже стоит вручную — и перерендерит `hyprland.lua` с новым `so_path`).
2. Перезайти в сессию (или `hyprctl reload`) — плагин грузится из системного пути.
3. Откат: вернуть предыдущую версию роли (hyprpm-путь восстановится сам, `hyprpm add` зарегистрирует hy3 заново); пакет `hyprland-plugin/hy3` удалить вручную при необходимости (он конфликтует с `gui-libs/hy3`, но не с hyprpm-кэшем).

## Open Questions

- Нет.
