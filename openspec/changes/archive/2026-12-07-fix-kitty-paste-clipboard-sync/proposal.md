# Proposal

## Why

В kitty привычная пользователю клавиша вставки `Shift+Insert` по умолчанию отображена на `paste_from_selection` (PRIMARY selection), а не на буфер обмена. На стеке spc (Hyprland 0.57.2 + Chrome под XWayland) актуальный PRIMARY до kitty доходит ненадёжно: композитор рассылает смены wl_data_device/primary-селекции только клиенту под фокусом, поэтому `Shift+Insert` (и средняя кнопка) в kitty регулярно вставляют устаревшее выделение вместо свежего буфера обмена. Кроме того, пользователь привык к единству буфера: «выделил мышкой → вставил», «Ctrl+C → Ctrl+V», «выделил → средняя кнопка» — а два раздельных буфера (PRIMARY и CLIPBOARD) расходятся и ломают эти сценарии при переключении между приложениями.

## What Changes

- Роль `kitty`: в деплоимый `kitty.conf` добавляются `map shift+insert paste_from_clipboard` и `mouse_map middle release ungrabbed paste_from_clipboard` — `Shift+Insert` и средняя кнопка в kitty вставляют из буфера обмена (проверенно работающий путь `paste_from_clipboard`), а не из PRIMARY (дефолт kitty мапит обе на `paste_from_selection`).
- Роль `hyprland`: появляется микродемон `clipboard-sync` — systemd user-юнит (по образцу waybar/dunst/hyprpaper из `hyprland.systemd_units`), зеркалящий PRIMARY↔CLIPBOARD:
  - два наблюдателя `wl-paste [--no-newline] --watch` (clipboard и primary) — единственный канал, который Hyprland оповещает безусловно, это data-control-протоколы (ext-data-control/wlr-data-control); wl-clipboard 2.3.0 предпочитает ext-data-control и для clipboard, и для primary (подтверждено исходниками Hyprland 0.57.2 и wl-clipboard 2.3.0);
  - зеркало `wl-copy` / `wl-copy -p`; защита от циклов — сравнение входящего содержимого с целевым буфером перед записью;
  - v1: только текст (картинки и бинарные MIME не зеркалятся).
- Роль `hyprland`: `wl-copy`/`wl-paste` (пакет `wl-clipboard`) добавляются в `required_binaries` — роли пакеты не ставят, проверка уже существующим механизмом `check.yaml`.
- Без BREAKING-изменений: поведение остальных биндов kitty и существующих юнитов не меняется.

## Capabilities

### New Capabilities

(нет — демон является сервисом пользовательской сессии роли `hyprland` по образцу waybar/dunst/hyprpaper и не выделяется в отдельную capability, чтобы не дробить организацию спецификаций «роль → capability»)

### Modified Capabilities

- `workstation/kitty`: новое требование — деплоимый `kitty.conf` содержит маппинги `shift+insert` и средней кнопки на `paste_from_clipboard`.
- `workstation/hyprland`: новое требование — демон `clipboard-sync` (user-юнит + скрипт) зеркалирует PRIMARY↔CLIPBOARD на wayland-workstation; бинарники `wl-copy`/`wl-paste` входят в проверку готовности роли.

## Impact

- `roles/kitty/templates/home/kitty/kitty.conf.j2` — одна строка маппинга (+комментарий).
- `roles/hyprland/defaults/main.yaml` — запись `clipboard-sync` в `systemd_units`, `wl-copy`/`wl-paste` в `required_binaries`.
- `roles/hyprland/files/home/hypr/scripts/clipboard-sync.sh` — статический скрипт зеркалирования (mode 0755; нет значений, зависящих от хоста/темы, — решение design.md #4); существующие задачи `user_part.yaml` (копирование статического дерева / рендер шаблонов / деплой и включение юнитов из `systemd_units`) переиспользуются без изменений механизма.
- Спецификации `openspec/specs/workstation/kitty/spec.md`, `openspec/specs/workstation/hyprland/spec.md` — синхронизируются при архивации change.
- Хост spc: требуется установленный `wl-clipboard` (уже стоит, 2.3.0); деплой точечный `--limit spc --tags kitty,hyprland`.
- Секреты не затрагиваются.