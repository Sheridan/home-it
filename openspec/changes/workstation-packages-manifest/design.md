# Design

## Context

Мотивация — в proposal.md. Механизм проверки пакетов уже существует (change
`package-manifest`, архив): модуль `library/portage_state.py` (read-only сверка с vdb:
установленность, USE, keyword; одинаковый вердикт в `--check` и apply) и переиспользуемая
check-задача `roles/portage/tasks/check_packages.yaml`. Вызов из чужой роли — только
через `set_fact packages_to_check` в контексте вызывающей роли + `include_role` без
`vars:` (vars на include_role вычисляются лениво в контексте portage-роли — затенение,
design D4 исходного change). Теги задач проверки — `[packages]`; теги роли в плейбуке
аддитивны, поэтому проверка выполняется и под `--tags <роль>`, и под `--tags packages`.
~30 ролей уже мигрированы по образцу `roles/flameshot/tasks/Gentoo/packages.yaml`.

Текущее состояние шести wayland-ролей (единый шаблонный чеклист):

- `tasks/check.yaml`: `shell: command -v` по `<role>.required_binaries` + `stat` по
  `<role>.required_paths` + assert «Не установлено (пакеты ставит пользователь)»;
- списки: defaults пяти ролей, `group_vars/all/hyprland.yaml` (generic-дерево),
  `host_vars/spc/{hyprland,ly,pipewire,wayland}.yaml` (полные effective-деревья);
- `flameshot` уже мигрирован наполовину: манифест `packages` в defaults +
  `tasks/Gentoo/packages.yaml`, но старый check.yaml с бинарниками остался;
- `hyprland`: инлайновая условная проверка hy3 (`when: hyprland.hy3.enabled | bool`) +
  отдельный stat-контроль `hyprland.hy3.so_path` (apply-режим);
- `hyprland.hy3.enabled: true` определён в `group_vars/all/hyprland.yaml` (значит
  переменная доступна в контексте любой задачи роли).

Ограничения:

- `workstations_wayland` = { spc }, spc — Gentoo; не-gentoo хостов в группе нет;
- тест-стражи: `tests/test_vars_layout.py` (CONCERNS требует `required_binaries`/
  `required_paths` в host-деревьях ly/wayland/pipewire как «ключей, читаемых
  потребителями»; host-деревья сверяются с эталонными defaults — ключи удаляются
  синхронно из обоих слоёв), `tests/test_package_manifest.py` (формат записей
  манифеста: `name` + опционально `state`/`use`/`unstable`/`x86_as_amd64`/`check_keyword`);
- источник истины о keyword — vdb хоста. `inspect_package` mcp-gentoo показал
  недостоверные `effective_keywords` (pipewire: `[]` при фактическом стабильном `amd64`;
  kitty/polychromatic: `amd64` при фактическом `~amd64`), поэтому флаги манифеста
  верифицированы прямыми прогонами `portage_state` (D2).

## Goals / Non-Goals

**Goals:**

- Шесть ролей проверяют пакеты существующим механизмом манифеста; гейт деплоя
  сохраняется: прогон роли (`--tags <роль>`) падает drift-отчётом до деплоя файлов.
- На spc после миграции — ноль ложных drift (все записи предверифицированы, D2).
- Удалить устаревший код/переменные/комментарии «пакеты устанавливает пользователь»
  и обновить тест-стражи и спеки (включая requirement про установку hy3).

**Non-Goals:**

- Установка/починка пакетов — вне change (mcp-gentoo, отдельная операция с разрешения
  оператора); найденный при верификации drift доказывается оператору, не чинится
  деплоем.
- Починка известного group-дрейфа `group_packages` (TODO.md: ai/spc) — отдельный change.
- Слой `host_packages` / разделение «зависимости роли vs инструменты хоста» — см. D1.
- Файловая целостность (вручную удалённые файлы пакетов) — философия манифеста:
  сверка по vdb, не по диску (D4).

## Decisions

### D1. Размещение: голый `packages` в defaults каждой роли (решение оператора)

Все атомы прежних чек-листов — в манифест `packages` defaults соответствующей роли,
включая сессионные приложения (waybar, telegram-desktop-bin, openrazer,
polychromatic, hyprshade, jgmenu и т.п.).

Почему: гейт деплоя сохраняется (проверка внутри роли падает до деплоя); конвенция
«defaults = значения эталонного spc» уже общерепозиторная; формулировка задачи —
«пакеты, нужные ролям».

Альтернативы: (а) сплит «ядро → defaults, сессионные тулзы → `host_packages`
host_vars/spc» — семантически чище для будущего второго workstation-хоста, но
тулзы перестают проверяться при прогоне роли (только стартовый шаг `play.yaml` —
отдельный прогон), а host-слой не может переопределить голый `packages`; отклонено
оператором. (б) `group_vars` группы `workstations_wayland` — файл не заведён, стек
одиночный; отклонено.

### D2. Карта бинарник → атом; флаги по vdb spc

Покрытие прежних чек-листов (проверено по CONTENTS/vdb spc): `hyprctl` и
`/usr/share/wayland-sessions/hyprland-uwsm.desktop` ← `gui-wm/hyprland`; `wpctl` ←
`media-video/wireplumber`; `wl-copy`/`wl-paste` ← `gui-apps/wl-clipboard`;
`alsactl`/`amixer` ← `media-sound/alsa-utils`; `blueman-applet` ←
`net-wireless/blueman`; `openrazer-daemon` ← `sys-apps/openrazer`;
`polychromatic-tray-applet` ← `sys-apps/polychromatic`; `gtk.portal` ←
`sys-apps/xdg-desktop-portal-gtk`; `ly@.service` ← `x11-misc/ly`.

Итоговые записи манифеста (флаги — по фактическим KEYWORDS vdb spc; все 24 атома
сверены прямым `portage_state` ad-hoc 2026-12-21, все `matches: true`):

| Роль | `packages` (defaults) |
|---|---|
| ly | `x11-misc/ly` (unstable) |
| kitty | `x11-terms/kitty` (unstable) |
| flameshot | `media-gfx/flameshot` (unstable, use imgur) — без изменений |
| pipewire | `media-video/pipewire`; `media-video/wireplumber`; `media-sound/alsa-utils`; `media-sound/easyeffects` |
| wayland | `sys-apps/xdg-desktop-portal`; `sys-apps/xdg-desktop-portal-gtk`; `gui-libs/xdg-desktop-portal-hyprland` (unstable) |
| hyprland | `gui-wm/hyprland` (unstable); `gui-apps/uwsm` (unstable); `gui-apps/hyprpaper` (unstable); `gui-apps/hyprshade` (unstable); `gui-apps/hyprpicker` (unstable); `gui-apps/waybar` (unstable); `gui-apps/wl-clipboard`; `x11-misc/dunst`; `x11-misc/jgmenu`; `net-wireless/blueman`; `net-im/telegram-desktop-bin` (unstable); `sys-apps/openrazer`; `sys-apps/polychromatic` (unstable); `media-sound/playerctl`; `media-video/wireplumber`; `app-misc/jq` (unstable); `hyprland-plugin/hy3` (unstable; условная — D3) |

Примечания: `telegram-desktop-bin` — фактический атом spc (vdb `7.4.4`, KEYWORDS
`-* ~amd64`; исходный `net-im/telegram-desktop` на хосте отсутствует); `jq` дублирует
`group_packages` (там уже `unstable: yes`) — осознанно, см. proposal; категории
неочевидны (`gui-wm/hyprland` из hyproverlay, `sys-apps/openrazer`), поэтому таблица
зафиксирована здесь как первоисточник для реализации.

### D3. Подключение проверки: `tasks/Gentoo/packages.yaml` во всех шести ролях

Единообразно с ~30 мигрированными ролями: файл `tasks/Gentoo/packages.yaml`
(`set_fact packages_to_check` + `include_role: portage, tasks_from: check_packages`,
тег `packages`) + include из `main.yaml` под тегом `packages`. `flameshot` — уже есть
(поправить заголовок include «Устанавливаем необходимые пакеты» → «Проверяем
необходимые пакеты»). `hyprland` — инлайновый hy3-блок переезжает в `packages.yaml`:

```yaml
packages_to_check: >-
  {{ packages if hyprland.hy3.enabled | bool
     else packages | rejectattr('name', 'equalto', 'hyprland-plugin/hy3') | list }}
```

(при `hy3.enabled: false` пакет hy3 из проверки исключается — семантика условия
сохраняется; комментарий в файле обязателен). Stat-контроль `hyprland.hy3.so_path`
(apply-режим) остаётся в `main.yaml` как есть.

Альтернативы: инлайн в `main.yaml` (как сейчас у hyprland) — отклонено (разнородность
с мигрированными ролями); unconditional-список без фильтра hy3 — отклонено (ломает
`hy3.enabled: false`).

### D4. `required_paths` удаляются целиком

Все проверяемые пути принадлежат пакетам манифеста (D2), поэтому файловые stat-проверки
избыточны; требование wayland-спеки про gtk.portal переформулировано на уровень пакета
`sys-apps/xdg-desktop-portal-gtk` (дельта). Трейдофф принят: ручное удаление файла
при установленном пакете чек не поймает (философия `system/package-manifest`:
сверка по vdb).

### D5. Тест-стражи

`tests/test_vars_layout.py`: обязательные ключи потребителей в CONCERNS для
ly/wayland/pipewire → `()`; ключи `required_binaries`/`required_paths` удаляются
синхронно из defaults и host-деревьев (тест сверяет host-дерево с эталонными defaults —
рассинхрон сломал бы его). `tests/test_package_manifest.py` — прогон на новые записи
(формат: только `name`/`unstable`/`use` — в допустимых ключах).

### D6. Purpose шести main-спеков

Дельты не меняют Purpose существующей возможности (правило openspec): формулировки
«устанавливает пользователь»/«бинарники» в Purpose `openspec/specs/workstation/*/spec.md`
правятся напрямую в том же батче реализации (шесть файлов, только Purpose).

## Risks / Trade-offs

- [Ложный drift из-за keyword/USE] → все 24 атома предверифицированы `portage_state`
  ad-hoc на spc (D2); финальный гейт — `--check` каждого роли; найденный drift
  докладывается оператору, фикс — через mcp-gentoo отдельно.
- [Атомы из оверлеев (hyproverlay/guru/spikyatlinux/bin-репо)] → `portage_state`
  читает только vdb, дерево не требуется; исчезновение оверлея вердикт не ломает.
- [Не-gentoo хост в `workstations_wayland`] → include `tasks/Gentoo/packages.yaml`
  упадёт отсутствием файла — то же поведение, что у мигрированных серверных ролей;
  сейчас группа = { spc }.
- [Jinja-фильтр hy3 в `packages_to_check`] → комментарий в файле + верификация
  `--check` (текущее состояние `hy3.enabled: true`; состояние false — юнит-логикой
  set_fact, без прогона на хост).
- [Удаление `required_paths`: файловая целостность вне контроля] → принято (D4).
- [Тест `test_vars_layout` строг к синхронности слоёв] → правка defaults и host_vars
  одним батчем на роль; полный прогон `python3 -m unittest discover -s tests -v`.

## Migration Plan

Только правки репозитория; хосты — исключительно read-only. Откат — `git revert`
(состояние хостов не менялось). Порядок: батчи по ролям (манифест + wiring + снос
старого кода + синхронная правка defaults/host_vars), затем тесты, затем Purpose
спеков; верификация — `--check --limit spc --tags <роль>` по шести ролям +
`deploy-linux-workstations.yaml --syntax-check` + юнит-тесты. Apply в этом change
отсутствует; разрешение оператора на apply не запрашивается.

## Open Questions

(нет — все развилки закрыты решениями оператора: D1, D4, scope hy3-спеки)