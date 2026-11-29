# Design

## Context

Диагностика на spc (flameshot v15, xdg-desktop-portal 1.20.4, xdg-desktop-portal-hyprland 1.5.0):

- Фронтенд порталов экспортирует публичный `org.freedesktop.portal.Screenshot` только если найден бэкенд `impl.portal.Access` (гейт есть и в 1.20.4 `src/xdg-desktop-portal.c:338`, и в 1.22.1 `init_screenshot()` — «The screenshot portal requires an access impl»). XDPH по дизайну не имеет диалогов и Access не даёт. `sys-apps/xdg-desktop-portal-gtk` (установлен пользователем вручную) даёт Access, и после перезапуска фронтенда Screenshot появился на шине; выбор gtk при `default=hyprland` шёл как «last-resort fallback» с g_warning — фиксация в portals.conf убирает варнинг и рандом.
- Фронтенд кэширует список `.portal`-файлов на старте: установка gtk-портала без перезапуска фронтенда эффекта не даёт (проверено живьём).
- Flameshot v15 на Wayland делает оверлей отдельным fullscreen-окном, а `flameshot gui` дополнительно создаёт плавающее окно `class=flameshot` (панель). Действующее hypr-правило `float+pin+move=[-1200,-1080]` из роли уводит это окно в недосязаемую область (зафиксировано: клиент в `(960,-1052)`, экран не гаснет, панель недоступна).
- Протокол пикера XDPH 1.5.0 (`src/shared/ScreencopyShared.cpp`, проверено по исходникам v1.5.0): `screencopy:custom_picker_binary` запускается как файл (exec, не shell, нужен shebang+exec bit) со stdin=/dev/null; в env передаются `XDPH_OUTPUT_SHARING_LIST` (`<len>:<name>:<x>:<y>:<w>:<h>;…`), `XDPH_WINDOW_SHARING_LIST` (`<handle32>[HC>]<class>[HT>]<title>[HE>]<window>[HA>]…`), `XDPH_WORKSPACE_SHARING_LIST_V3`; на stdout ожидается ровно `[SELECTION]<флаги>/<тип>:<id>`, флаг `r` включает выдачу restore-токена; вместе с `screencopy:allow_token_by_default=1` это даёт запоминание источника без диалогов. Типы: `screen:<имя>`, `window:<handle32>`, `workspace:<имя>`, `region:…`.
- Пользовательский выбор: диалогов при шаринге не нужно вообще («всегда разрешено»), но возможность occasionally шарить конкретное окно должна сохраниться.

## Goals / Non-Goals

**Goals:**
- Print → полноэкранный оверлей flameshot без ручных правок конфигов на хосте, воспроизводимо ролью.
- ScreenCast-запросы (Jitsi/браузер) проходят без единого диалога, источник — заданный монитор, повторные сессии по токену.
- Редкий шаринг отдельного окна — без системного диалога, по явномy действию пользователя.
- Всё деплоится ролями идемпотентно (`--check --diff` чистый после применения).

**Non-Goals:**
- Установка пакетов ролями (правило wayland-стека: пакеты ставит пользователь, роль проверяет).
- Автоматизация клика «Allow» в access-диалоге GTK (permission-store заполняется одним кликом на приложение, см. Migration).
- Подавление Qt-предупреждений `QFont::fromString` и установка шрифтов.
- Пикер воркспейсов/регионов — только monitor по умолчанию и active-window.

## Decisions

1. **Access=gtk явно в portals.conf, а не «fallback фронтенда».** Фронтенд и так подбирает gtk для Access как last-resort, но это сопровождается `g_warning "Choosing gtk.portal ... as a last-resort fallback"` и зависит от порядка обхода реализаций; явная строка `org.freedesktop.impl.portal.Access=gtk` детерминирована. Альтернатива — waiting на Access в XDPH: upstream принципиально отказался от диалогов, не рассматриваем. В `required_paths` добавляем `/usr/share/xdg-desktop-portal/portals/gtk.portal` — чеклист роли поймает отсутствие пакета до деплоя.

2. **Пикер — скрипт-обёртка над нативным `hyprland-share-picker` с форсированием токена (уточнено после первой итерации).** Первая версия всегда молча отдавала фиксированный монитор, но браузер показывает в своём списке только то, что выдал портал (XDPH за сессию даёт ровно один stream; опция `multiple` в XDPH не реализована — «unused option multiple»), и выбор сужался до 1 экрана/1 окна. Дефолт изменён: обёртка запускает нативный пикер XDPH (в нём полный список окон и мониторов), перехватывает его `[SELECTION]…`-строку и дополняет флаги буквой `r` — токен запоминания выдаётся всегда, поэтому перезаросы браузера и повторные шаринги того же источника XDPH пропускает без диалога (ветка «restore data valid, not prompting»). Диалоги разрешений сняты permission-store'ом («всегда»). Быстрые режимы без диалога сохранены как opt-in: маркер `~/.config/hypr/share-picker-mode` = `auto` (монитор `default_output`, пусто — первый в `XDPH_OUTPUT_SHARING_LIST`) или `window` (active-window из `hyprctl activewindow -j`, address truncate до 32 бит и сверка с `XDPH_WINDOW_SHARING_LIST`; при несшаримом окне — откат на монитор, не аборт). Маркер one-shot. Выбор python3, а не shell: разбор env-списков с `[HC>]`-разделителями в shell хрупкий.

3. **xdph.conf деплоится ролью `wayland`, а не `hyprland`.** Файл `~/.config/hypr/xdph.conf` читает XDPH (процесс порталов), а не Hyprland; семантически это конфигурация порталов, уже «живущая» в роли wayland (portals.conf там же). Ключи: `screencopy:allow_token_by_default=1`, `screencopy:custom_picker_binary=~/.local/bin/…` (путь абсолютный, XDPH не раскрывает `~` — пишем `/home/<user>/.local/bin/xdg-portals-share-picker`). Скрипт кладётся в `~/.local/bin/` с mode 0755 (exec bit — обязательное условие CProcess).

4. **Window-правило flameshot: заменить на upstream-набор, а не удалить (уточнено при имплементации).** Изначальный план «удалить правило целиком» оказался неверен для v15: без float/pin/decorate=false окно редактора тайлится и обрезается. Заменено на рекомендованный upstream набор (float/pin/no_anim/no_blur/no_shadow; `move 0 0` для заголовка `flameshot`; центрирование по курсору для `flameshot-pin`) — «парковка» в отрицательные координаты при этом устранена. Bind переведён на `flameshot screen --number <активный монитор> --edit` (гайд flameshot для Hyprland), переменная `pin_move` удалена.

5. **Перезапуск портального стека — ручной шаг, не задача роли.** Роль, убивающая пользовательские D-Bus-сервисы, ломает активные сессии и противоречит «роли не лезут в сессионный рантайм». В tasks — верификация post-deploy вручную (перезапуск сессии или `systemctl --user` + перезапуск XDPH).

## Risks / Trade-offs

- [Протокол пикера изменится в новой версии XDPH] → формат зафиксирован по тегу v1.5.0 в design; скрипт при неразобранном входе печатает `[XDPH_PICKER_ERROR]` и не ломает запрос молча; чеклист роли фиксирует наличие XDPH-бинарника.
- [Маркер window-режима устаревает, если пользователь записал его и не начал шаринг] → one-shot: следующий запрос «съест» режим; риск осознанный и документируется комментарием в файле.
- [Restore-токенremember-механики распространяется и на window-режим] → принято: после первого window-шаринга тот же токен может переиспользоваться браузером; при смене источника достаточно нового window-запроса (токен выдаётся заново на новой сессии).
- [gtk-портал тянет за собой GTK-зависимости и может перехватить другие интерфейсы] → portals.conf задаёт только Access; остальные fallback-интерфейсы (Settings/FileChooser…) уже штатно идут в gtk, поведение не меняется.
- [Перезапуск только фронтенда без XDPH (или наоборот) даст рассинхрон конфигов] → в миграции явно указан полный цикл перезапуска обоих.
- [«Вообще без диалога выбора» при полном списке источников недостижимо] → подтверждено по актуальной документации XDPH (2026-11): в категории `screencopy` есть только `max_fps`, `allow_token_by_default`, `custom_picker_binary`, `force_shm` — опции автоприёма нет, а `custom_picker_binary` — единственный перехватываемый крючок. Чтобы браузер сам перечислял все окна всех мониторов, порталу нужны мультистримы (`multiple`), которых в XDPH нет: это upstream-фича, не конфиг. Принято пользователем как потолок; полностью тихий путь остаётся через маркер `auto`/`window`.

## Migration Plan

1. Деплой: `ansible-playbook <linux-workstations playbook> --limit spc --tags wayland,flameshot`.
2. Пользователь перезапускает сессию Hyprland (либо: `pkill -f 'libexec/xdg-[d]esktop-portal'` + `pkill -x xdg-desktop-por` для XDPH, сервисы поднимутся заново).
3. Первый запрос Screenshot/ScreenCast от нового приложения покажет один GTK access-диалог — «Allow» (разрешение хранится в permission-store, дальше молча).
4. Откат: git revert коммита + перезапуск порталов; деплоемые файлы — пользовательские конфиги, системное состояние не меняется.

## Open Questions

(нет)

Решено с пользователем: монитор по умолчанию для шаринга — центральный 4K (`DP-3`), задаётся в `host_vars/spc/wayland.yaml` как `wayland.portal.screencast.default_output: DP-3`; общий дефолт defaults остаётся пустым (первый монитор XDPH) для других хостов.
