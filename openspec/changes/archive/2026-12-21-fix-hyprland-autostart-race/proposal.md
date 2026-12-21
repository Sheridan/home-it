# Proposal

## Why

С 30.11 (Hyprland, обновлённый 25.11) на старте сессии стал регулярным шторм перекладки мониторов (`[FallbackStateKeeper] Launch timeout of 2000ms exceeded`): shell-ретраи waybar (3 попытки по 5 c, вывод в `/dev/null`) не переживают его — бар не поднимается, `StatusNotifierWatcher` не регистрируется, и весь `user`-блок автостарта дополнительно ждёт гейт полные 20 секунд («приложения не стартуют»). Дополнительно в `ps` навсегда остаются шелл-обёртки автостарта (`pgrep X || cmd &` — `&` привязывается ко всему списку), а watchdog Hyprland оставляет в `$XDG_RUNTIME_DIR/hypr/` мёртвые каталоги инстансов, на которые опираются сторонние скрипты.

## What Changes

- Приложения композитора (waybar, dunst, hyprpaper) переходят со shell-ретраев на **systemd user-юниты**, привязанные к `hyprland-session.target`: `Restart=always` с backoff без лимита (переживает шторм перекладки), логи в journalctl вместо `/dev/null`.
- Роль деплоит `~/.config/systemd/user/hyprland-session.target` (на spc его нет — `systemctl --user start hyprland-session.target` от exec композитора падал молча) и `system-autostart.sh` делает `systemctl --user restart hyprland-session.target` после `import-environment` — юниты получают свежий `HYPRLAND_INSTANCE_SIGNATURE`/`WAYLAND_DISPLAY` на каждый логин.
- Из `hyprland.autostart.hyprland` удаляются waybar/dunst/hyprpaper (их супервизит systemd); в shell-фазах остаются `hyprshade` и `wallpaper.sh`.
- Гейт `user`-фазы по `org.kde.StatusNotifierWatcher` укорочен 20с → 10с (с супервизором трей поднимается сам; гейт остаётся только для иконок).
- Исправлены шелл-обёртки автостарта: `pgrep X || cmd &` → `if`-форма / `exec` в фоновых подредактированных оболочках — скрипты не остаются «висящими» родителями демонов.
- `system-autostart.sh` чистит мёртвые каталоги `$XDG_RUNTIME_DIR/hypr/*` (кроме текущего `HYPRLAND_INSTANCE_SIGNATURE`), чтобы тулзы не натыкались на несуществующие инстансы.
- `wallpaper-change.sh` приведён к hyprwire-IPC hyprpaper 0.8.x (только `hyprctl hyprpaper wallpaper …`): убраны мёртвые `preload`/`unload` (ошибки каждый цикл) и трекер предыдущих обоев в `/tmp`.

## Capabilities

### New Capabilities

(нет)

### Modified Capabilities

- `workstation/hyprland`:
  - «Поэтапный автостарт сессии (system → hyprland → user)»:_way_бар/уведомления/обои больше не элементы shell-фазы; тайм-аут гейта воркера сокращён; обёртки автостарта не переживают запуск приложений._
  - Новое поведение в рамках той же способности: супервизор systemd user-юнитов приложений композитора (`hyprland-session.target`, рестарт с backoff, journal, свежее окружение сессии) и очистка мёртвых каталогов инстансов Hyprland.

## Impact

- `roles/hyprland`: новые шаблоны `home/systemd/user/*.j2` (target + 3 сервиса), правки `tasks/user_part.yaml`, `defaults/main.yaml` (списки `autostart.hyprland`), шаблонов `scripts/{system,hyprland,user}-autostart.sh.j2`, комментарий `autostart.lua.j2`.
- Деплой только на `spc` (единственный хост `workstations_wayland`); поведение при `--tags hyprland --limit spc`.
- Наблюдаемость: `~/.local/state/hypr/{waybar,dunst,hyprpaper}.log` (user-journald на хостах роли отсутствует) вместо отсутствующих логов крашей; `ps` без осиротевших шелл-обёрток.
