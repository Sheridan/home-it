# Proposal

## Why

Тема оформления задаёт Qt-шрифты строками «длинного» legacy-формата (`"Comfortaa,11,-1,5,400,0,0,0,0,0,0,0,0,0,1,Regular,0,0"`), которые Qt 6.9+ (на spc — qtbase 6.11.3) больше не разбирает: `QFont::fromString` возвращает невалидный шрифт, и все Qt6-приложения (KeePassXC, Flameshot) рендерят текст битыми глифами/тофу. Эксперименты на живых окнах подтвердили: та же строка в коротком формате `"Comfortaa,11,-1,5,400,0"` применяется корректно, с кириллицей.

## What Changes

- В файле темы `roles/hyprland/defaults/themes/github-dark.yaml` значения `desktop_theme.qt.font_general` и `desktop_theme.qt.font_fixed` переводятся на короткий legacy-формат из шести полей (`семейство,размер,-1,5,вес,italic`) — единственный проверяемый на Qt 6.11 формат, который qt6ct применяет корректно.
- Никаких изменений шаблона `qt6ct.conf.j2`, ролей или порядка деплоя: формат значений в теме — единственная причина битого рендера (подтверждено A/B-тестами с подменой `XDG_CONFIG_HOME` на spc).

Вне объёма (фиксировались в исследовании, оформляются отдельно при необходимости): размещение шрифтов темы (Comfortaa, KeaniaOne) средствами Ansible вместо ручных копий в `~/.fonts`, несуществующая гарнитура `Comfortaa Mono` в `fonts.mono`/`terminal`, дубли шрифтов в `~/.fonts` и `~/.local/share/fonts`.

## Capabilities

### New Capabilities

(нет)

### Modified Capabilities

- `workstation/wayland`: требование «Оформление wayland-клиентов из темы» уточняется — строки шрифтов Qt в теме SHALL быть в формате, который Qt 6.9+ корректно разбирает при применении через qt6ct; добавляется сценарий проверки читаемого рендера Qt6-приложения кириллицей шрифтом темы.

## Impact

- `roles/hyprland/defaults/themes/github-dark.yaml` — два значения (`qt.font_general`, `qt.font_fixed`).
- Деплой: роль `wayland` (шаблон `home/qt6ct/qt6ct.conf.j2` подхватит новые значения), хосты группы `workstations_wayland`.
- Побочный эффект: у пользователей перезапишется `~/.config/qt6ct/qt6ct.conf` (секция `[Fonts]`) — это и есть цель.
