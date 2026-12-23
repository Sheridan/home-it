# Proposal

## Why

Change `fix-kitty-paste-clipboard-sync` (2026-12-07) слил буферы обмена: демон
`clipboard-sync` (роль `hyprland`) зеркалирует PRIMARY↔CLIPBOARD в обе стороны.
Побочный эффект ломает основной рабочий сценарий: «копирую текст
(Ctrl+C) → выделяю текст, который надо заменить, → вставляю (Ctrl+V)». Любое
выделение мышкой в любом приложении уходит в PRIMARY и демоном зеркалируется в
CLIPBOARD, стирая только что скопированное — вставка приносит выделенный текст
вместо скопированного. Это не баг демона, а его определение: единство буферов
несовместимо с раздельными буферами X11, где «копируй → выдели цель → вставь»
— штатный сценарий замены. Пользователь принимает раздельные буферы (CLIPBOARD
для Ctrl+C/Ctrl+V, PRIMARY для выделения/средней кнопки) и возвращает их.

Второй источник того же симптома внутри терминала — `copy_on_select yes` в
`kitty.conf`: выделение мышкой в kitty дописывается в CLIPBOARD (и без демона).

## What Changes

- **BREAKING** (поведение сессии): роль `hyprland` перестаёт деплоить демон
  `clipboard-sync` — удаляются скрипт
  `roles/hyprland/files/home/hypr/scripts/clipboard-sync.sh`, запись юнита в
  `hyprland.systemd_units` (`group_vars/all/hyprland.yaml`,
  `host_vars/spc/hyprland.yaml`) и задача выставления exec-бита
  (`roles/hyprland/tasks/user_part.yaml`). Добавляются явные задачи очистки на
  хосте: stop/disable юнита, удаление unit-файла, скрипта и state-файлов
  `~/.local/state/hypr/clipboard-sync.last-*` (у роли нет универсального
  механизма удаления устаревших юнитов; прецедент — `layout.hy3`). Буферы
  PRIMARY и CLIPBOARD становятся независимыми.
- Роль `kitty`: `copy_on_select yes` → `copy_on_select no` — выделение в kitty
  больше не пишет в буфер обмена (в Linux выделение и так автоматически идёт в
  PRIMARY; значение `primary` у `copy_on_select` в kitty 0.51.1 не является
  системным — оно трактуется как имя приватного буфера, проверено по исходникам
  v0.51.1 `kitty/options/utils.py`). Маппинги `shift+insert` и средней кнопки на
  `paste_from_clipboard` СОХРАНЯЮТСЯ: PRIMARY-путь на Hyprland 0.57.2 (версия на
  spc, проверена 2026-12-23) ненадёжен — сброс состояния primary от XWayland-окон
  и рассылка изменений только сфокусированному клиенту.
- Принятые размены (осознанно): сценарий «выделил → Ctrl+V в другом приложении»
  (сценарии «Выделение мышкой становится доступным для Ctrl+V» и
  «Копирование в одном буфере становится вставкой из другого» спека
  `workstation/hyprland`) прекращает работать — его X11-замена «выделил →
  средняя кнопка» остаётся; средняя кнопка в kitty по-прежнему вставляет из
  CLIPBOARD (не из свежего выделения); средняя кнопка в XWayland-GUI-приложениях
  может вставлять устаревший primary — существующий баг композитора 0.57.2, он
  не зависел от демона.
- Пакет `gui-apps/wl-clipboard` остаётся в пакетном манифесте роли `hyprland`
  (безвреден, полезен для диагностики буферов); операции через mcp-gentoo не
  требуются.

## Capabilities

### New Capabilities

(нет)

### Modified Capabilities

- `workstation/hyprland`: требование «Синхронизация буферов обмена
  clipboard-sync» REMOVED — роль больше не деплоит демон зеркалирования буферов;
  буферы PRIMARY/CLIPBOARD независимы.
- `workstation/kitty`: новое требование ADDED — выделение в kitty не пишет в
  буфер обмена (`copy_on_select no`), буфер обмена засоряется только явным
  копированием. Требование «Вставка из буфера обмена по Shift+Insert и средней
  кнопке» остаётся без изменений (маппинги сохраняются).

## Impact

- Код: `roles/hyprland/files/home/hypr/scripts/clipboard-sync.sh` (удаление),
  `roles/hyprland/tasks/user_part.yaml` (удаление задачи exec-бита + задачи
  очистки), `group_vars/all/hyprland.yaml` и `host_vars/spc/hyprland.yaml`
  (убрать запись `clipboard-sync` из `systemd_units`),
  `roles/kitty/templates/home/kitty/kitty.conf.j2` (`copy_on_select no`,
  обновление комментария).
- Хост spc (единственный в группе `workstations_wayland`): юнит
  `clipboard-sync.service` останавливается, отключается и удаляется; скрипт и
  state-файлы удаляются. Файлы остальных юнитов (`waybar`, `dunst`,
  `hyprpaper`) не меняются — перезапуск `hyprland-session.target` не
  требуется.
- Пакетный манифест и установленные пакеты не меняются.
- Деплой точечный: `--limit spc --tags hyprland,kitty`, check-first
  (`--check --diff`), apply — с разрешения оператора (правила
  `workflow/llm-operations`).