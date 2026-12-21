# Tasks

> Правило прогона (AGENTS.md, workflow/llm-operations): все прогоны на хосты — только
> `--check`/read-only с `--limit spc`; apply в этом change отсутствует (правки только
> репозитория). Найденный drift — доложить оператору, фиксация через mcp-gentoo
> отдельной операцией с разрешения оператора. `DEPRECATION WARNING` в выводе прогона
> — занести в `DEPRECATION.md` (правило 7).

## 1. Стражи и baseline

- [x] 1.1 Baseline юнит-тестов до правок: `python3 -m unittest discover -s tests -v` —
      зелёный на текущем состоянии (зафиксировать отправную точку); verify: вывод
      `OK (N tests)`.
- [x] 1.2 Обновить `tests/test_vars_layout.py`: в `TestFlattenedHostTrees.CONCERNS`
      обнулить обязательные ключи-потребителей (`'ly': ('ly', ())`, `'wayland':
      ('wayland', ())`, `'pipewire': ('pipewire', ())`), поправить docstring/комментарии
      про `required_binaries/required_paths`; verify:
      `python3 -m unittest tests.test_vars_layout -v` — зелёный на текущем состоянии
      (страж проверяет минимум ключей, их удаление сломает тесты только в батче 2).

## 2. Миграция ролей (манифест + wiring + снос старого кода)

Шаблон check-файла (дословно с `roles/flameshot/tasks/Gentoo/packages.yaml`, D3/D4):
`set_fact packages_to_check` + `include_role: {name: portage, tasks_from: check_packages}`,
теги `[packages]`; include из `main.yaml` первой задачей под тегом `packages`.

- [x] 2.1 Роль `ly`: в defaults — голый `packages: [{name: x11-misc/ly, unstable: true}]`
      и удалить `required_binaries`/`required_paths` из дерева `ly`; создать
      `tasks/Gentoo/packages.yaml`; в `main.yaml` добавить include packages и убрать
      include `check.yaml`; удалить `tasks/check.yaml`; в `host_vars/spc/ly.yaml` удалить
      `required_binaries`/`required_paths`. Verify:
      `ansible-playbook deploy-linux-workstations.yaml --check --limit spc --tags ly` —
      проверка `x11-misc/ly` выполнена (matches), прогон без ошибок;
      `grep -rn "required_" roles/ly host_vars/spc/ly.yaml` — пусто.
- [x] 2.2 Роль `kitty`: то же — `packages: [{name: x11-terms/kitty, unstable: true}]`,
      удалить `required_binaries` из defaults и `host_vars` (файл `host_vars/spc/kitty.yaml`
      отсутствует — проверить), `tasks/Gentoo/packages.yaml`, include в `main.yaml`,
      удалить `tasks/check.yaml`. Verify: `--check --limit spc --tags kitty` —
      `x11-terms/kitty` matches; `grep -rn "required_" roles/kitty` — пусто.
- [x] 2.3 Роль `pipewire`: `packages: [media-video/pipewire, media-video/wireplumber,
      media-sound/alsa-utils, media-sound/easyeffects]` (все стабильные, без `unstable`),
      удалить `required_binaries`/`required_paths` из defaults и `host_vars/spc/pipewire.yaml`,
      `tasks/Gentoo/packages.yaml`, include, удалить `tasks/check.yaml`. Verify:
      `--check --limit spc --tags pipewire` — 4 атома matches; grep пуст.
- [x] 2.4 Роль `wayland`: `packages: [sys-apps/xdg-desktop-portal,
      sys-apps/xdg-desktop-portal-gtk, {name: gui-libs/xdg-desktop-portal-hyprland,
      unstable: true}]`, удалить `required_paths` из defaults и `host_vars/spc/wayland.yaml`,
      `tasks/Gentoo/packages.yaml`, include, удалить `tasks/check.yaml`. Verify:
      `--check --limit spc --tags wayland` — 3 атома matches; grep пуст.
- [x] 2.5 Роль `flameshot`: заголовок include в `main.yaml` — «Проверяем необходимые
      пакеты» (было «Устанавливаем необходимые пакеты»); удалить `tasks/check.yaml` и его
      include; в defaults удалить `required_binaries` и поправить устаревший комментарий
      «Пакет ставится задачей установки (Gentoo/packages.yaml)...» (манифест `packages` и
      `tasks/Gentoo/packages.yaml` уже есть — не трогать). Verify:
      `--check --limit spc --tags flameshot` — `media-gfx/flameshot` (unstable, USE imgur)
      matches; `grep -rn "required_" roles/flameshot` — пусто.
- [x] 2.6 Роль `hyprland`: дополнить defaults `packages` атомами из design D2
      (`gui-wm/hyprland`, `gui-apps/{uwsm,hyprpaper,hyprshade,hyprpicker,waybar}` —
      unstable; `gui-apps/wl-clipboard`, `x11-misc/{dunst,jgmenu}`, `net-wireless/blueman`,
      `sys-apps/openrazer`, `media-sound/playerctl`, `media-video/wireplumber` — стабильные;
      `net-im/telegram-desktop-bin`, `sys-apps/polychromatic`, `app-misc/jq` — unstable;
      `hyprland-plugin/hy3` — существующая запись); создать `tasks/Gentoo/packages.yaml` с
      условным фильтром hy3 (`packages if hyprland.hy3.enabled | bool else packages |
      rejectattr('name', 'equalto', 'hyprland-plugin/hy3') | list`, комментарий обязательен);
      в `main.yaml` заменить инлайновый hy3 set_fact/include на include packages-файла,
      stat-контроль `hyprland.hy3.so_path` сохранить как есть; в `tasks/check.yaml` удалить
      блоки бинарников/путей и итоговый assert (проверки dunst-monitor и id воркспейсов —
      сохранить); удалить `required_binaries`/`required_paths` из `group_vars/all/hyprland.yaml`
      и `host_vars/spc/hyprland.yaml` (комментарий «бинарники включены в
      required_binaries» — переформулировать про манифест). Verify:
      `--check --limit spc --tags hyprland` — все атомы манифеста matches, проверки
      dunst/workspaces проходят;
      `ansible localhost -m debug -a 'msg={{ [{"name": "hyprland-plugin/hy3"}, {"name": "x"}] | rejectattr("name", "equalto", "hyprland-plugin/hy3") | list }}'`
      — фильтр оставляет `x`; `grep -rn "required_" roles/hyprland group_vars/all/hyprland.yaml host_vars/spc/hyprland.yaml` — пусто.

## 3. Спеки

- [x] 3.1 Обновить Purpose шести main-спеков `openspec/specs/workstation/{ly,kitty,
      pipewire,wayland,flameshot,hyprland}/spec.md`: убрать формулировки «устанавливает
      пользователь»/«проверка бинарников» → «пакетный манифест роли» (дельты требований
      уже в change; Purpose дельтами не меняется — правка напрямую, design D6). Verify:
      `grep -rn "пользовател" openspec/specs/workstation/*/spec.md` — в Purpose
      шести спецификаций формулировок про установку пользователем нет;
      `openspec validate workstation-packages-manifest` — без ошибок (warnings
      `--strict` о длине — допустимы: длинные требования Keybindings/clipboard-sync
      унаследованы из main-спеки, MODIFIED-блок не режется ради длины).

## 4. Финальная верификация (только read-only)

- [x] 4.1 Полный прогон юнит-тестов: `python3 -m unittest discover -s tests -v` —
      зелёный (включая `test_package_manifest` на новые записи и обновлённый
      `test_vars_layout`); `ansible-playbook deploy-linux-workstations.yaml --syntax-check`.
- [x] 4.2 Сводный чек-прогон всех шести ролей: `ansible-playbook
      deploy-linux-workstations.yaml --check --diff --limit spc --tags
      wayland,kitty,ly,flameshot,hyprland,pipewire` — все пакетные проверки matches,
      ошибок ansible нет; расхождения/дрейф (если есть) — доложить оператору отдельным
      пунктом (фикс — через mcp-gentoo, вне этого change).
- [x] 4.3 Финальный grep устаревшей модели: `grep -rn "required_binaries\|required_paths"
      roles/ group_vars/ host_vars/ tests/` — пусто; `grep -rn "устанавливает
      пользователь\|ставит пользователь" roles/ group_vars/ host_vars/` — пусто.

## Workflow follow-up

- Заархивировать change после review (дельты specs синхронизируются в main specs).
- Drift, найденный на 4.2, фиксировать отдельной операцией через mcp-gentoo
  с разрешения оператора (установка/починка пакетов — вне Ansible).
- Известный group-дрейф `group_packages` (TODO.md) — отдельный change.