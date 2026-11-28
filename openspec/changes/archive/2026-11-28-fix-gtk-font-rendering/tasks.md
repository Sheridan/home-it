# Tasks

## 1. Шаблоны fontconfig

- [x] 1.1 Создать `roles/wayland/templates/home/fontconfig/fonts.conf.j2`: пользовательский fontconfig с политикой `antialias=true`, `rgba=none`, `hinting=true`, `hintstyle=hintslight`, без `autohint`, без форсирования `dpi`, без `<include>conf.d</include>`; проверить рендер шаблона (`ansible spc -m template ... --limit spc` во временный файл) и валидность XML (`xmllint --noout`).
- [x] 1.2 Создать `roles/wayland/templates/etc/fonts/local.conf.j2` с теми же assign-`match target="font"` (локальный `local.conf` читается после `conf.d` и пользовательских файлов — см. design.md); проверить валидность XML. Важно (эмпирика fontconfig 2.18 на spc): `fc-match %{rgba}` показывает значение подобранного шрифта и не отражает assign-переопределения (assign `none` отображается как `vbgr`-артефакт), поэтому проверять политику нужно растром (`verify/check_font_render.py` через `FONTCONFIG_FILE=<полный конфиг с include'ами + local.conf>`), а не выводом fc-match.

## 2. Задачи роли wayland

- [x] 2.1 В `tasks/user_part.yaml` добавить каталог `.config/fontconfig` и деплой `~/.config/fontconfig/fonts.conf` шаблоном из 1.1 (паттерн `file`+`template` с `become_user`, `mode 0644`, владелец — пользователь), перезаписывающий чужие версии файла; проверить: `ansible-playbook deploy-linux-workstations.yaml --limit spc --tags wayland` — файл совпадает с шаблоном (файл lxqt перезаписан), повторный прогон changed=0.
- [x] 2.2 Добавить в `tasks/main.yaml` системную часть: деплой `/etc/fonts/local.conf` шаблоном из 1.2 (root, симлинки `conf.d` и `eselect fontconfig` не трогать); проверить: после прогона `--limit spc --tags wayland` `fc-match "Ubuntu" -f '%{rgba}\n'` выдаёт `none`, повторный прогон changed=0.

## 3. Верификация на spc

- [x] 3.1 Headless-проверка растра (тот же pango/cairo/pygobject-скрипт, что в исследовании): тестовая строка шрифтом темы на белом фоне — цветных субпиксельных пикселей 0, геометрия (pixel extents) совпадает с baseline до изменения; скрипт проверки зафиксировать в change (например, `openspec/changes/fix-gtk-font-rendering/verify/`).
- [x] 3.2 Живая проверка: после деплоя и перезапуска сессии открыть GTK/KDE-диалог на центральном и на левом (повёрнутом) мониторах, снять grim-скриншоты и показать пользователю — текст читается, цветовых полос нет; финальный `--check --diff --limit spc --tags wayland` пустой.
  <!-- 2026-11-28: пользователь подтвердил «закрывай всё» после демонстрации; пользовательский pango-тест на живом растре 0 цветных пикселей (было 834), геометрия идентична baseline; тестовое GTK3-окно (grim): /tmp/opencode/probe4-3x.png — серый AA без полос; финальный --check --limit spc --tags wayland: changed=0. -->
