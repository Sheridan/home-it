# Proposal

## Why

На spc сломаны оба Wayland-пути захвата: Print не запускает oверлей flameshot (фронтенд xdg-desktop-portal не экспортирует `org.freedesktop.portal.Screenshot`, т.к. для него обязателен бэкенд `impl.portal.Access`, которого в hyprland-стеке нет; window-правило float/pin дополнительно «паркует» окно GUI за пределами штатного поведения), а каждый запрос шаринга экрана (Jitsi в браузере) показывает диалог `hyprland-share-picker` «Select what to share» — пользователю нужно «всегда разрешено» без вопросов, с сохранением редкой возможности шарить отдельное окно.

## What Changes

- Роль `wayland`: в `portals.conf.j2` — явная строка `org.freedesktop.impl.portal.Access=gtk`; в `required_paths` — `/usr/share/xdg-desktop-portal/portals/gtk.portal` (пакет `sys-apps/xdg-desktop-portal-gtk` ставит пользователь; роль только проверяет). Без Access-бэкенда Screenshot-портал не появляется на шине ни в xdp 1.20, ни в 1.22.
- Роль `wayland`: новый деплой каждому не-root пользователю — скрипт-автопикер `~/.local/bin/xdg-portals-share-picker` (протокол stdout `[SELECTION]<флаги>/<тип>:<id>` v1.5.0) и `~/.config/hypr/xdph.conf` с `screencopy:custom_picker_binary` и `screencopy:allow_token_by_default=1`. По умолчанию всегда шарится указанный монитор (переменная `wayland.screencast.default_output`, по умолчанию — первый в списке XDPH) с флагом `r` (запомнить токеном); при `XDPH_PICK=window` скрипт шарит сфокусированное окно — ручной выбор окна остаётся, диалогов нет.
- Роль `flameshot`: убрать из `flameshot.lua.j2` window-правило float/pin/fullscreen_state/move (наследие X11-«парковки», мешает полноэкранному oверлею) и переменную `pin_move` из defaults; bind Print и запуск демона остаются.
- Документированные ручные шаги (не автоматизируются ролью): перезапуск сессии/портал-сервисов после деплоя (фронт кэширует список `.portal`-файлов на старте) и один клик «Allow» в access-диалоге на приложение (permission-store запоминает).

Вне объёма: установка пакетов ролями; установка шрифтов Comfortaa/KeaniaOne; подавление безвредного Qt-предупреждения `QFont::fromString` в логах.

## Capabilities

### New Capabilities

(нет)

### Modified Capabilities

- `workstation/wayland`: «Конфиг порталов» — добавляется явный выбор `Access=gtk` и проверка наличия gtk-портала; «Проверка готовности сессии» — gtk-портал в чеклисте; новое требование «Бесшовный выбор источника шаринга» (автопикер + xdph.conf вместо диалога «Select what to share»).
- `workstation/flameshot`: «Конфигурация flameshot из переменных» — `flameshot.lua` деплоит только bind/демон, без float/pin/move-правила; oверлей Print может занимать весь экран.

## Impact

- `roles/wayland`: `defaults/main.yaml` (required_paths, `portal.screencast`), `templates/home/xdg-desktop-portal/portals.conf.j2`, новые шаблоны `home/bin/xdg-portals-share-picker.j2`, `home/hypr/xdph.conf.j2`, `tasks/user_part.yaml`.
- `roles/flameshot`: `templates/home/hypr/flameshot.lua.j2`, `defaults/main.yaml`.
- Хост spc: состояние пользовательских файлов `~/.config/xdg-desktop-portal/portals.conf`, `~/.config/hypr/xdph.conf`, `~/.local/bin/xdg-portals-share-picker`, `~/.config/hypr/flameshot.lua`; поведение порталов после перезапуска сессии.
- Зависимость от пользователя: пакет `sys-apps/xdg-desktop-portal-gtk` (уже установлен на spc).
