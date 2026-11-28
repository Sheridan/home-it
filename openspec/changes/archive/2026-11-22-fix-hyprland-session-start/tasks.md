# Tasks

## 1. Dunst: монитор по имени

- [x] 1.1 В `roles/hyprland/defaults/main.yaml` поменять `hyprland.dunst.monitor` на `top` и обновить комментарий (имя-ключ, не индекс); проверить: `ansible-playbook playbooks/deploy-linux-workstations.yaml --limit spc --syntax-check` проходит, `--diff` на следующем шаге показывает новое значение
- [x] 1.2 В `templates/home/hypr/dunst/main.conf.j2` заменить вычисление `monitor = index+1` на резолв ключа `hyprland.dunst.monitor` в имя выхода из `merged_vars.wayland.monitors` (печать `monitor = <имя>`); неизвестный ключ — ошибка роли до деплоя (assert в задаче проверки или `dict2items`-фильтр с fail); проверить: `--check --diff` на spc показывает `monitor = HDMI-A-1`, проверка на выдуманном ключе падает с внятным сообщением
- [x] 1.3 Прогнать роль на spc и убедиться: в `~/.config/hypr/dunst/main.conf` `monitor = HDMI-A-1`; `systemctl --user restart dunst` (или перезапуск dunst в сессии) + `notify-send test` — окно на верхнем мониторе (визуально, пользователь)

## 2. hy3: синхронная загрузка из конфига

- [x] 2.1 Добавить переменную `hyprland.hy3.so_path` (defaults, шаблон `/var/cache/hyprpm/{{ i_user.name }}/hy3/hy3.so`, фактическое значение вычисляется в user_part для каждого пользователя); проверить: `playbooks/dump-merged-vars.yaml` на spc содержит ожидаемый путь для sheridan
- [x] 2.2 Убедиться, что установка hy3 (`hy3_user.yaml`) выполняется раньше деплоя `hyprland.lua` в `user_part.yaml`, при необходимости переставить; проверить: `--check --diff --start-at-task` порядок задач/задач-гарантов чтения
- [x] 2.3 В `templates/home/hypr/hyprland.lua.j2` при `hy3.enabled` вставить `hl.plugin.load("{{ so_path }}")` до `dofile("layout.hy3.lua")` и удалить `hl.exec_cmd("hyprpm reload -n")`; проверить: в отрендеренном на spc файле `plugin.load` стоит раньше `layout.hy3` и строки `hyprpm reload` нет
- [x] 2.4 В `templates/home/hypr/autostart.lua.j2` удалить `hl.exec_cmd("hyprpm reload -n")` из start-хэндлера (guaranteed-загрузку делает конфиг); проверить: в отрендеренном autostart.lua нет `hyprpm`
- [x] 2.5 Перед деплоем конфигов добавить гейт: при `hy3.enabled` и не в `--check` — `stat` файла `so_path`, отсутствие → ошибка с текстом «запустите регистрацию hy3/соберите плагин»; в `--check` — warning; проверить: прогон роли на spc проходит гейт, `--check` без сессии не падает, временная порча пути в inventory-переменной даёт ошибку гейта

## 3. Персистентный лог сессии

- [x] 3.1 Создать `tasks/log_part.yaml` (include из `tasks/main.yaml`, become): каталог `/var/log/hyprland` (root:root 0755), `/var/log/hyprland/<user>` (0700, владелец — пользователь) для каждого non-root из `users`, `/etc/tmpfiles.d/hyprland.conf`, `/etc/logrotate.d/hyprland` (daily, rotate 7, copytruncate, su user); проверить: после прогона сущности на spc созданы, повторный прогон даёт changed=0, `logrotate -d /etc/logrotate.d/hyprland` без ошибок
- [x] 3.2 В `defaults/main.yaml` добавить `hyprland.logging.enabled: true` и `hyprland.logging.dir: /var/log/hyprland`; в `hyprland.lua.j2` `debug.disable_logs` рендерить из переменной (default false), `enable_stdout_logs` сохранить; проверить: в отрендеренном hyprland.lua `disable_logs = false`
- [x] 3.3 В `templates/home/hypr/autostart.lua.j2` в start-хэндлер добавить (при `logging.enabled`) перенос инстанс-лога: `tail -n +1 -F $XDG_RUNTIME_DIR/hypr/$HYPRLAND_INSTANCE_SIGNATURE/hyprland.log >> {{ dir }}/$USER/hyprland-$(date +%Y%m%d-%H%M%S).log`; проверить: строка есть в отрендеренном файле

## 4. Интеграционная проверка на spc

- [x] 4.1 Прогнать роль на spc полностью, перелогиниться (пользователь) и проверить без ручных перезагрузок: layout hy3 работает сразу, оповещения на HDMI-A-1, waybar один и с иконками трея (blueman/polychromatic/telegram), kitty автостарта на левом мониторе, в `/var/log/hyprland/sheridan/` свежий файл с событиями после первого кадра (строки `[executor]`, загрузки плагинов); зафиксировать результаты в заметке change
- [x] 4.2 Повторный прогон роли: changed=0 по всем группам задач; проверить вывод `PLAY RECAP`/`--check` без diff

## 5. Поэтапный автостарт (system / hyprland / user)

- [x] 5.1 `defaults/main.yaml`: убрать блок `autostart.run`, завести `autostart.system|hyprland|user` по design.md (system: portal×2, openrazer; hyprland: waybar delay+guard, hyprshade, dunst, hyprpaper, wallpaper.sh; user: blueman, polychromatic, telegram, kitty `--class autostart` с guard'ами); добавить `terminal_autostart: {workspace: 14, monitor: left}`; проверить: `--syntax-check`
- [x] 5.2 `autostart.lua.j2` + `scripts/{system,hyprland,user}-autostart.sh.j2` (0755): start-хэндлер палит три скрипта; system — tail-пересылка лога, gsettings icon-theme (убран config-time из `hyprland.lua`), демоны; hyprland — delay `{ sleep N; …; } &` вместо `hl.timer` (перезагрузки конфига после Start убивают `m_luaTimers`), waybar с `retry: 3` (перезапуск каждые 5 с до «выжил», старт-гонка layer-shell), guard'и dunst/hyprpaper; user — опрос `NameHasOwner org.kde.StatusNotifierWatcher` 0.5с×40, guard-запуск записей; все долгоживущие команды фоном (`&`), иначе sh ждёт первое GUI-приложение (`blueman-applet` вешал скрипт); `lib/process.lua` оставлен (нужен `flameshot.lua` из роли flameshot) с правкой `pgrep` без `-x`; проверить: `sh -n`/luajit на отрендеренных файлах
- [x] 5.3 Размещение autostart-kitty: `hl.window_rule` по классу `^autostart$` → воркспейс `terminal_autostart.workspace`, `hl.workspace_rule` воркспейса на выход монитора `terminal_autostart.monitor` (резолв ключа в output через `wayland.monitors`, неизвестный ключ — ошибка роли); проверить: в windows-rules.lua на spc обе строки с DP-2/14, обычные правила не изменены
- [x] 5.4 Деплой на spc: `hyprctl reload config-only` в живой сессии не плодит дублей (блоки только в start-хэндлере); повторный прогон роли changed=0; проверить `PLAY RECAP` и счётчики процессов до/после reload

## Workflow follow-up

- После реализации и проверки — архивирование change (`openspec-archive-change`), delta-требования попадут в `openspec/specs/workstation/hyprland/spec.md`.
