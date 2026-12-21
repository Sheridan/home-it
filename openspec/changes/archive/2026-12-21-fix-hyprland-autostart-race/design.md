# Design

## Context

Диагностика 01.12 (spc): Autostart-фазы запускаются `hyprland.start` (autostart.lua), но с 30.11 шторм перекладки мониторов (`[FallbackStateKeeper] Launch timeout of 2000ms exceeded` в логах сессии) накрывает окно ретраев waybar (+3/+8/+13 c), все 3 попытки умирают при маппинге слоя, вывод — в `/dev/null`. Мёртвый waybar ⇒ нет `org.kde.StatusNotifierWatcher` ⇒ `user-autostart.sh` ждёт гейт полные 20 с. В логах сессии виден `systemctl --user start hyprland-session.target` (exec композитора/uwsm), но самого юнита target на хосте нет — старт падает молча. Окружение пользователя при этом импортируется (`systemctl --user show-environment` отдаёт актуальные `HYPRLAND_INSTANCE_SIGNATURE`/`WAYLAND_DISPLAY`). В `$XDG_RUNTIME_DIR/hypr/` — 3 каталога инстансов, живой один (с `hyprland.lock`). systemd на хосте — 261. Mотивация — proposal.md - Why.

## Goals / Non-Goals

**Goals**
- waybar/dunst/hyprpaper поднимаются независимо от длительности шторма старта; краши видны в journal.
- Юниты получают свежий HIS/WAYLAND_DISPLAY на каждый логин без зависимости от корректности logout-обвязки.
- Shell-фазы автостарта: только разовые команды; никаких долговременных шелл-обёрток.
- Мусорные каталоги инстансов не мешают определению живого инстанса.

**Non-Goals**
- Не трогаем совместимость `wallpaper-change.sh` с hyprpaper 0.8.5 (`hyprctl hyprpaper loaded`) — отдельная проблема.
- Не переводим на юниты trade-апплеты (`user`-фаза) и терминал автостарта — им нужен GUI-контекст/воркспейс-правила, shell остаётся.
- Не трогаем `xdg-desktop-portal*` (уже перезапускаются systemd-юнитами сессии).

## Decisions

**D1. Супервизор — systemd user-юниты, а не shell `while true`.**
`Restart=always` + `RestartSec=2` + `RestartMaxDelaySec=30` + `RestartSteps=5` (systemd ≥254, на хосте 261) + `StartLimitIntervalSec=0`. Альтернатива — бесконечный цикл в `hyprland-autostart.sh`: не даёт ни логов, ни ограничения между сессиями, ни идемпотентности деплоя; отказ. Логи — `StandardOutput=append:%h/.local/state/hypr/<имя>.log`: live-проверка показала, что systemd на spc собран без user-journald (`journalctl --user` пуст, `user-journald.service` отсутствует), а пакеты роль не ставит.

**D2. Target принадлежит роли; вход — `restart` из `system-autostart.sh`, не `start`.**
Деплоим `~/.config/systemd/user/hyprland-session.target` (без `StopWhenUnneeded` — на живой проверке target с ним самоликвидировался до запуска members, т.к. ничем внешним не требуется), юниты `PartOf=hyprland-session.target`, `After=hyprland-session.target`, `WantedBy` (enable создаёт wants-линки). `system-autostart.sh` делает `systemctl --user import-environment WAYLAND_DISPLAY HYPRLAND_INSTANCE_SIGNATURE XDG_CURRENT_DESKTOP` и `systemctl --user restart hyprland-session.target`. Именно `restart`, а не `start`: при следующем логине target может остаться active с юнитами на мёртвом сокете прошлого инстанса — `start` был бы no-op с несвежим окружением. `PartOf` обеспечивает каскадный stop при остановке target. Альтернатива — связка `PartOf=graphical-session.target` (wiki Hyprland): зависим от того, что ly/uwsm гасят graphical-session при logout; `restart`-подход не зависит вообще ни от чего и самовосстанавливается.

**D3. Исполняемые команды юнитов — из переменных темы/роли, пути конфигов — `%h`.**
`ExecStart` waybar наследует параметры из удалённой записи `autostart.hyprland` (путь конфига waybar остаётся тем же). Дефолт `hyprland.waybar.package.name` не вводим: бинарники уже в списке проверки бинарников роли.

**D4. Перезапуск live-сессии с деплоем — только при изменении юнит-файлов.**
`daemon-reload` + `enable` идемпотентны; `systemctl --user restart hyprland-session.target` из задачи ansible выполняется по `when:` «хотя бы один юнит-файл изменился» — повторный прогон роли changed=0 и не дёргает живую сессию (проверено требованиями спецификации).

**D5. Обёртки: POSIX-корректные формы.**
`pgrep X || cmd &` парсится как `(pgrep X || cmd) &` — подоболочка становится родителем демона навсегда. Форма без задержки: `if pgrep X >/dev/null 2>&1; then :; else cmd & fi`. Форма с задержкой: `{ sleep N; if pgrep X >/dev/null 2>&1; then :; else exec cmd; fi } &` — `exec` заменяет подоболочку приложением. Ветка `retry` в шаблоне остаётся (в дефолтах больше не используется).

**D6. Гейт воркера: 10 с (20×sleep 0.5).**
20 с имели смысл, когда от воркера зависел «весь смысл трея»; с супервизором waybar поднимается позже сам — longer wait только задерживает trade-апплеты. Альтернатива — убрать гейт совсем: иконки, стартующие до воркера, теряют трей (проверено практикой), остаётся укороченный.

**D7. Очистка каталогов — в `system-autostart.sh` с guard'ом.**
`[ -n "${HYPRLAND_INSTANCE_SIGNATURE:-}" ] || skip`; `rm -rf` всего в `$XDG_RUNTIME_DIR/hypr/` кроме `$HYPRLAND_INSTANCE_SIGNATURE`. Альтернатива — systemd-path/timer: оверинжиниринг для одной строки на старте сессии.

## Risks / Trade-offs

- [После logout юниты с `Restart=always` краш-лоупятся до следующего логина (мёртвый сокет)] → backoff до 30 с, journal rate-limited; следующий логин `restart`-ом target всё выравнивает. Полное решение — logout-обвязка ly/uwsm, вне скоупа.
- [`systemctl --user restart hyprland-session.target` в system-фазе стартует раньше, чем композитор создал сокет (юниты падают на старте)] → это и есть штатный путь супервизора: `Restart=always` поднимает после готовности; в отличие от shell-ретраев попыток не три.
- [Конфиг юнитов кочует между `defaults` и шаблонами] → пути конфигов задаются один раз в переменных `hyprland.systemd.*`, shell-шаблоны их не дублируют (записей waybar/dunst/hyprpaper в `autostart.hyprland` больше нет).
- [hyprpaper-юнит стартует раньше готовности `hyprpaper.conf`] → файл деплоится ролью до юнитов (тот же `user_part.yaml`, порядок задач).
- [Ansible `become_user` + `systemctl --user`] → задача передаёт явно `XDG_RUNTIME_DIR=/run/user/<uid>` и `DBUS_SESSION_BUS_ADDRESS=unix:path=/run/user/<uid>/bus`.

## Migration Plan

1. Деплой `ansible-playbook deploy-linux-workstations.yaml --limit spc --tags hyprland` (check+diff сначала).
2. На живой сессии target стартует задачами роли (`restart` при changed) — бар/dunst/hyprpaper переезжают под systemd без перелога.
3. Откат — revert коммита роли + повторный деплой; shell-версии фаз возвращаются вместе с дефолтами `autostart.hyprland` (юниты останутся в `~/.config/systemd/user` — удалить вручную/следующим прогоном с `state: absent` не предусмотрено, т.к. путь отката — возврат к прежним файлам роли).

## Open Questions

- Отключать ли enable-линки юнитов при `hyprland.enabled`-сценарии выключения ролей — нет сценария «hyprland без роли» на других хостах; отложено.
