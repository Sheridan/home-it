# Tasks

## 1. Порталы: Access-бэкенд и конфиг ролью `wayland`

- [x] 1.1 В `roles/wayland/defaults/main.yaml` добавить `/usr/share/xdg-desktop-portal/portals/gtk.portal` в `required_paths` и ключ `portal.screencast: {default_output: ""}`, в `host_vars/spc/wayland.yaml` задать `wayland.portal.screencast.default_output: DP-3` (центральный 4K); проверить `ansible-playbook deploy-linux-workstations.yaml --limit spc --tags wayland --check --diff` — чеклист проходит, ошибка requirements отсутствует
- [x] 1.2 В `roles/wayland/templates/home/xdg-desktop-portal/portals.conf.j2` добавить `org.freedesktop.impl.portal.Access=gtk`; верификация: `ansible-inventory`-независимый рендер шаблона (или `--check --diff` показывает ожидаемую строку)

## 2. Автопикер шаринга (XDPH)

- [x] 2.1 Создать шаблон `roles/wayland/templates/home/bin/xdg-portals-share-picker.j2` (python3, shebang, режимы `screen`/`window` по one-shot-файлу `~/.config/hypr/share-picker-mode`, флаги `r`, парсинг `XDPH_OUTPUT_SHARING_LIST`/`XDPH_WINDOW_SHARING_LIST`, вывод `[SELECTION]…`, stderr `[XDPH_PICKER_ERROR]` при неразобранном входе); прогнать скрипт вручную с фейковым `XDPH_OUTPUT_SHARING_LIST='3:DP-2:0:0:1920:1200;'` — печать `[SELECTION]r/screen:DP-2`
- [x] 2.2 Создать шаблон `roles/wayland/templates/home/hypr/xdph.conf.j2` (`screencopy:allow_token_by_default=1`, `screencopy:custom_picker_binary=/home/<user>/.local/bin/xdg-portals-share-picker`)
- [x] 2.3 В `roles/wayland/tasks/user_part.yaml` деплоить скрипт в `~/.local/bin/` (mode 0755, владелец — пользователь, каталог создать) и `~/.config/hypr/xdph.conf` (каталог `.config/hypr` создать); верификация: `--check --diff --limit spc --tags wayland` показывает два новых файла, повторный прогон после деплоя — changed=0

## 3. Flameshot: убрать парковку окна

- [x] 3.1 В `roles/flameshot/templates/home/hypr/flameshot.lua.j2` заменить X11-правило float/pin/move с «парковкой» на upstream-набор (float/pin без декораций, окно редактора в (0,0)), bind — `flameshot screen --number <активный> --edit`; в `defaults/main.yaml` удалить `pin_move`; верификация: `grep -rn pin_move roles/flameshot/` пусто, на хосте после reload окно редактора 3840x2160 в (0,0) на активном мониторе

## 4. Деплой и живая верификация на spc

- [x] 4.1 Деплой точечно: `ansible-playbook deploy-linux-workstations.yaml --limit spc --tags wayland,flameshot`; затем перезапуск портального стека/сессии (ручной шаг, доложить пользователю)
- [x] 4.2 Проверить Print: oверлей flameshot затемняет экран на весь экран, панель инструментов в видимой области (screenshot через grim), в `journalctl --user`/stderr нет «Нет такого интерфейса org.freedesktop.portal.Screenshot»; `busctl --user introspect org.freedesktop.portal.Desktop /org/freedesktop/portal/desktop | grep portal.Screenshot` непусто
- [x] 4.3 Проверить шаринг: в браузере (Jitsi/Meet) запрос демонстрации экрана стартует без диалога «Select what to share» сразу с центрального 4K-монитора (`wayland.portal.screencast.default_output: DP-3` в `host_vars/spc/wayland.yaml`); записать маркер `window` и убедиться, что следующий запрос шарит сфокусированное окно без диалога
- [x] 4.4 Идемпотентность: повторный `--check --diff --limit spc --tags wayland,flameshot` — changed=0, diff пуст; `python3 -m tests.test_secret_policy` зелёный

## 5. Пикер: полный список источников (итерация 2 по фидбеку пользователя)

- [x] 5.1 Переписать `home/bin/xdg-portals-share-picker.j2`: без маркера — запуск `hyprland-share-picker --allow-token`, перехват `[SELECTION]…` и форсирование флага `r`; маркеры `auto`/`window` — быстрые режимы; отмена пикера = exit 1 без `[XDPH_PICKER_ERROR]`; верификация: PATH-shim пикера без `r` -> скрипт печатает `[SELECTION]r/…`
- [x] 5.2 Деплой `--limit spc --tags wayland`, перезапуск XDPH; живьём: запрос ScreenCast без токена поднимает окно пикера со всеми мониторами/окнами (grim-скриншот), отмена -> response!=0; с маркером `auto` — response=0 за <0.5 c без окна
- [x] 5.3 Идемпотентность `--check --diff` changed=0; коммит

## Workflow follow-up

- Синхронизация дельт в основные спеки и архивация change (`openspec-sync-specs`, затем `openspec-archive-change`) — после подтверждённой верификации.
- Отдельный кандидат-полировка (вне объёма): переход qt6ct-шрифтов на новый формат, убирающий `QFont::fromString` warnings.
