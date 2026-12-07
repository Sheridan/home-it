# Tasks

## 1. Spike-проверки на spc (до написания скрипта)

- [x] 1.1 Проверить модель флагов wl-clipboard и round-trip побайтовой точности: у `wl-copy` НЕТ флага `--no-newline` (копирует stdin как есть; `-n/--trim-newline` тримит хвостовой `\n` входа), `--no-newline` есть только у `wl-paste`; проверить `printf 'x\n\ny' | wl-copy` → свежий `wl-paste --no-newline` побайтово равен входу, и `printf 'x\n\ny' | wl-copy -p` → свежий `wl-paste -p --no-newline` аналогично; верификация: совпадение байт-в-байт в обе стороны. Примечание: тест временно занимает буферы сессии (primary на момент ревью содержит SYNC-TEST-PRIM-42, перетрётся следующим выделением); приём set_selection/set_primary_selection от нефокусированного клиента и чтение обоих буферов свежими процессами уже подтверждены 2026-12-07 (design.md, Context)

## 2. Роль kitty: маппинг Shift+Insert

- [x] 2.1 В `roles/kitty/templates/home/kitty/kitty.conf.j2` после `copy_on_select yes` добавить `map shift+insert paste_from_clipboard` с комментарием-обоснованием (дефолт kitty — `paste_from_selection`; change fix-kitty-paste-clipboard-sync); верификация: `ansible-playbook deploy-linux-workstations.yaml --limit spc --tags kitty --check --diff` показывает добавленную строку в диффе kitty.conf
- [x] 2.2 В `roles/kitty/templates/home/kitty/kitty.conf.j2` добавить `mouse_map middle release ungrabbed paste_from_clipboard` — средняя кнопка тоже на буфер обмена (решение design.md #7: PRIMARY-путь ненадёжен из-за сброса состояния primary в Hyprland 0.57.2 — Risks); обновить комментарий над маппингами; верификация: `--check --diff --tags kitty --limit spc` показывает строку, после точечного деплоя развёрнутый kitty.conf содержит обе строки

## 3. Роль hyprland: демон clipboard-sync

- [x] 3.1 В `roles/hyprland/defaults/main.yaml` добавить `wl-copy` и `wl-paste` в `hyprland.required_binaries`; верификация: задача проверки роли на spc проходит (бинарники установлены), список в диффе `--check` включает новые бинарники
- [x] 3.2 Создать `roles/hyprland/files/home/hypr/scripts/clipboard-sync.sh` (shebang `#!/bin/bash`, mode 0755 в git): два фоновых наблюдателя `wl-paste --no-newline --watch` и `wl-paste -p --no-newline --watch`; обработчик каждого направления: пропуск пустого содержимого, сравнение с целевым буфером (`wl-paste --no-newline` / `wl-paste -p --no-newline`), зеркало `wl-copy` / `wl-copy -p` (stdin как есть, без доп. флагов); в конце скрипта `wait -n` — смерть первого наблюдателя завершает скрипт, и systemd перезапускает юнит целиком (голый `wait` скрывал бы мёртвое направление); верификация: `bash -n` проходит, файл деплоится в `~/.config/hypr/scripts/clipboard-sync.sh` с exec-битом (задача копирования статического дерева + отдельная задача `file: mode '0755'` в `user_part.yaml` — `copy` exec-бит источника не сохраняет, обнаружено при первом деплое)
- [x] 3.3 В `roles/hyprland/defaults/main.yaml` добавить в `hyprland.systemd_units` запись `clipboard-sync` с `description` и `exec: %h/.config/hypr/scripts/clipboard-sync.sh`; верификация: `--check --diff` показывает создание `%h/.config/systemd/user/clipboard-sync.service`, после деплоя `systemctl --user status clipboard-sync` — active (enabled)

## 4. Деплой и интеграционная проверка на spc

- [x] 4.1 Прогнать `ansible-playbook deploy-linux-workstations.yaml --limit spc --tags kitty,hyprland --check --diff` — без ошибок, диффы соответствуют ожидаемым изменениям; верификация: вывод check-прогона чистый
- [x] 4.2 Точечный деплой `ansible-playbook deploy-linux-workstations.yaml --limit spc --tags kitty,hyprland` (строго с `--limit spc` и тегами — правила репозитория); верификация: задачи завершились без failed, kitty.conf на месте, юнит создан и включён
- [x] 4.3 Ручной матричный тест в сессии spc: (а) Ctrl+C в Chrome → Shift+Insert в kitty; (б) Ctrl+C в Chrome → средняя кнопка в kitty (через remap на CLIPBOARD); (в) выделение мышкой в Chrome → Ctrl+V в любом приложении (через зеркало демона P→C); (г) выделение мышкой в kitty → средняя кнопка в Chrome; (д) выделение мышкой в Chrome → Shift+Insert в kitty; верификация: во всех случаях вставлен ожидаемый текст; `systemctl --user status clipboard-sync` active, лог `~/.local/state/hypr/clipboard-sync.log` без циклических записей. Примечание: средняя кнопка в GUI-приложениях (не kitty) может вставлять устаревший primary из-за бага Hyprland 0.57.2 (design.md, Risks) — это не отказ демона
- [x] 4.4 Убедиться, что kitty перечитал конфиг (при `auto_reload_config` — автоматически; иначе перезапуск kitty пользователем); верификация: Shift+Insert в kitty вставляет из буфера обмена (повтор 4.3а после перезапуска)

## Workflow follow-up

- Заархивировать change (`openspec-archive-change`): синхронизировать delta-спеки в `openspec/specs/workstation/kitty/spec.md` и `openspec/specs/workstation/hyprland/spec.md`.
- Закоммитить изменения по конвенции репозитория (pre-commit хук проверки секретов: `python3 -m tests.test_secret_policy`).