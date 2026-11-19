# Design

## Context

См. proposal.md — Why. Текущее состояние роли:

- `files/home/hypr/layout.hy3.lua` — черновик со статичными цветами/биндами; `dofile` к нему закомментирован в `templates/home/hypr/hyprland.lua.j2:49-50`, `general.layout = "dwindle"` (строка 57).
- `tasks/check.yaml` — общий для всех wayland-ролей read-only чек `required_binaries`/`required_paths` из `merged_vars[ansible_role_name]` (`check_mode: false` + assert).
- `tasks/user_part.yaml` — per-user цикл: создание каталогов, `copy` статичного дерева `files/home/hypr/`, затем `template`-ы (копирование дерева не удаляет лишние файлы в dest).
- `templates/home/hypr/binds.lua.j2` — макросы `kb(name)`/`opts(name)`: клавиши из `merged_vars.hyprland.keybindings`, action в шаблоне. SUPER подставляется lua-переменной `mod`, прочие моды — литералом (`mods: [SUPER, SHIFT]` → `mod .. " + SHIFT + a"`).
- В автозапуске уже есть `hyprpm reload -n` (`defaults/main.yaml`, autostart.start) — загрузка/пересборка hyprpm-плагинов при старте сессии.
- hy3 (github.com/outfoxxed/hy3): требует `general:layout = hy3`; Lua-фабрики `hl.plugin.hy3.*`; конфиг-неймспейс `plugin.hy3.{tabs,autotile}`; Lua-конфиг хоста требует hyprland 0.55+. `hyprpm add` клонает и собирает плагин сразу, `hyprpm reload` грузит в запущенную сессию.

## Goals / Non-Goals

**Goals:**
- hy3 включён на spc «из коробки» (`hyprland.hy3.enabled: true` по умолчанию), отключается одной переменной хоста без правки роли.
- Конфиг hy3 живёт по конвенциям роли: тема → палитра/шрифт, переменные → геометрия/autotile/клавиши, action'ы → шаблон.
- Идемпотентность и дружелюбие к `--check` (включая per-user hyprpm-часть).

**Non-Goals:**
- Установка системных пакетов (тулчейн, hyprland-заголовки) — по-прежнему зона ответственности пользователя.
- hyprfocus и прочие плагины (файл остаётся закомментированной заготовкой).
- hy3-specific интеграции waybar (windowcount и т.п.) — вне рамок.
- Автоматический перезапуск сессии Hyprland после установки плагина.

## Decisions

### 1. hyprpm-состояние читаем из `hyprpm list`, изменения — условными задачами
Новый `tasks/hy3_user.yaml` в цикле `user_part.yaml` (все задачи `become: true, become_user: i_user.name`):
1. `command: hyprpm list` c `check_mode: false`, `changed_when: false` — реестр не требует запущенной сессии.
2. Факт «hy3 зарегистрирован и включён» — regex по выводу (`hy3` + признак enabled; точный формат вывода зафиксировать задачей при первом прогоне на spc).
3. При отсутствии: `hyprpm add {{ hyprland.hy3.url }}` (timeout 900 — сборка на хосте), затем `hyprpm enable hy3`. В `--check` обе задачи только сообщают changed.

Альтернатива — безусловно гонять `hyprpm add` c `failed_when: false`: скрытые реальные ошибки клонирования/сборки. Отклонено.
Альтернатива — парсить `~/.config/hypr/hyprpm.toml`: формат чаще меняется, чем CLI-вывод. Отклонено, но regex вывода изолируем в одном месте (риск формата — ниже).

### 2. Чек тулчейна — аддитивная переменная в общем check.yaml
`check.yaml` общий для wayland-ролей, поэтому не hyprland-специфичной правкой: цикл бинарников становится `required_binaries + required_binaries_extra`, где `required_binaries_extra` берётся из `merged_vars[ansible_role_name].required_binaries_extra | default([])`. В дефолтах hyprland: `hyprland.required_binaries_extra: []`, а тулчейн (`git, cmake, g++, pkg-config`) дописывается в дефолтах внутри включённой ветки `hyprland.hy3` и добавляется к проверке только при `hyprland.hy3.enabled` (Jinja-условие в самом check-цикле: `+ (hy3.required_binaries if enabled else [])` реализуется через `set_fact` перед циклом). Другие роли не затронуты (переменной нет → пустой список).

### 3. Подключение и layout — один источник: `hyprland.hy3.enabled`
В `hyprland.lua.j2`: `{% if hy3.enabled %} general.layout = "hy3"` + `dofile(layout.hy3.lua)` после основных настроек (после `hl.config` композитора, перед `workspaces.lua` — конфиг-блоки плагина должны идти после загрузки плагина; `hl.plugin.hy3` доступен после hyprpm-reload, в headless-рендере это просто lua-файл). Отдельная переменная `hyprland.layout` не вводится — два источника могут разойтись с `enabled`. Блоки `dwindle`/`master` в конфиге остаются (гипотетически нужны при выключенном hy3, hy3 их игнорирует).

### 4. `layout.hy3.lua.j2` вместо статичного файла
- `defaults/main.yaml`: ветка `hyprland.hy3`: `enabled: true`, `url: https://github.com/outfoxxed/hy3`, `required_binaries: [git, cmake, g++, pkg-config]`, `tabs: {height: 18, padding: 2, radius: 4, border_width: 1, text_height: 9, text_padding: 1}`, `autotile: {enable: true, trigger_width: 800, trigger_height: 500}`.
- Палитра вкладок — из темы тем же паттерном, что рамки в `hyprland.lua.j2` (`"rgba({{ theme.colors.X[1:] }}<alpha>)"`): active/active_alt → `accent_dark`, active_border(+alt) → `success`, inactive → `border`/`muted` с альфой, текст → `text`; шрифт вкладок — `desktop_theme.fonts.ui` (в черновике `font .. " Bold"` сохраняется).
- Бинды — новые ключи `keybindings` (конфликтов с `binds.lua` нет): `hy3_group_horizontal {d}`, `hy3_group_vertical {s}`, `hy3_group_tab {z}`, `hy3_group_opposite {r}`, `hy3_focus_raise {a}`, `hy3_focus_lower {A→SHIFT+a}`, `hy3_lock_tab {x}`, `hy3_expand {e}`, `hy3_expand_base {SHIFT+e}`, `hy3_move_focus_left/right/up/down {SUPER+стрелки}`, `hy3_tab_prev {SUPER+comma}`, `hy3_tab_next {SUPER+period}`. Макросы `kb`/`opts` дублируются в шаблоне (2-строчный макрос vs связность шаблонов — выбрана автономность).
- `files/home/hypr/layout.hy3.lua` удаляется из репозитория; задача `file: state: absent` в `user_part.yaml` под `when: not hy3.enabled` убирает устаревший черновик с хостов при выключенном hy3 (при включённом файл перезаписывается шаблоном — cleanup до template иначе ломал бы идемпотентность).

### 5. Версионирование hy3/hyprland не автоматизируем
hy3 требует совпадения тегов с версией hyprland; на spc hyprland — release, hyprpm сам подбирает тег `hl<version>` (для untagged builds — master). Роль не пинит revision (гиперпиннинг потребовал бы синхронизации с обновлениями hyprland; open question ниже).

## Risks / Trade-offs

- [Формат вывода `hyprpm list` меняется между версиями hyprpm] → детект «зарегистрирован/включён» в одной задаче-regex; при рассинхроне задача просто повторит add/enable (changed, но не сломается); зафиксировать фактический вывод в задаче apply.
- [`hyprpm add` собирает плагин долго или падает без hyprland-заголовков] → таймаут 900s; тулчейн в cheклисте; сборка только при первой регистрации (changed), повторные прогоны мгновенны.
- [Версия hy3 не совпала с hyprland (git-сборка hyprland)] → плагин не загрузится в сессию; в README/комментарии дефолтов — указание на соответствие тегов; при необходимости пользователь пинит вручную.
- [Первый запуск плагина только после перезапуска сессии (`hyprpm reload -n`)] → принимается: роль не трогает живую сессию; в выводе задачи — подсказка.
- [hy3-бина-навигация SUPER+стрелки может понадобиться другому дистрибутору окон в будущем] → всё в `keybindings`, конфликт решается host_vars.

## Migration Plan

1. Применить роль к spc: регистрация/сборка hy3 per-user (первый прогон — самая долгая задача), деплой `layout.hy3.lua`, обновлённый `hyprland.lua` (layout=hy3).
2. Перезапуск сессии Hyprland (logout/login через ly) → `hyprpm reload -n` грузит hy3.
3. Rollback: `hyprland.hy3.enabled: false` в host_vars → layout возвращается на dwindle, подключение hy3 убирается, зарегистрированный плагин остаётся в hyprpm (безопасно, грузиться не будет).

## Open Questions

- Нужен ли отдельный `hy3.movetoworkspace`/`hy3.killactive` вместо штатных биндов — решается на практике использования, клавиши уже в переменных.
