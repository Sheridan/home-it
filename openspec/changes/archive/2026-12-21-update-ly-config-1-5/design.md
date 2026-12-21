# Design

## Context

Мотивация — в proposal.md. Кратко: роль `ly` деплоит конфиг старого формата,
на spc установлен ly 1.5.0 (guru, 2026-12-19), а `/etc/ly/config.ini` на хосте
вручную смержен поверх дефолтов 1.5.0 и является источником правды.

Факты, влияющие на подход:

- Production-конфиг spc побайтово совпадает с дефолтным `res/config.ini`
  ly v1.5.0 (после подстановок ebuild'а: `$PREFIX_DIRECTORY` → `/usr`,
  `$CONFIG_DIRECTORY` → `/etc`) плюс 14 пользовательских значений и
  комментарий про углы. Это подтверждено diff'ом с upstream.
- Дефолты в коде (`Config.zig`) и дефолты в bundled `config.ini` расходятся
  для части опций (`start_cmd`, `session_log`, `doom_*_color`,
  `corner_top_left` с/без `binds`). Прода-конфиг соответствует bundled-файлу,
  поэтому зеркало — production/bundled-файл, а не дефолты кода.
- Роль применяется только к spc (группа `workstations_wayland`), через
  `deploy-linux-workstations.yaml --tags ly`.
- Ограничения workflow (AGENTS.md): check-first, apply только с разрешения
  оператора, точечный прогон `--limit` + `--tags`.
- Паттерн host_vars D7/P3: `host_vars/spc/ly.yaml` — полное дерево переменных
  роли (generic-значения из defaults + оверрайды хоста).

## Goals / Non-Goals

**Goals:**

- Шаблон роли деплоит на spc конфиг, побайтово совпадающий с текущим
  production-конфигом, кроме заменяемого комментарий-заголовка (решение
  оператора); верификация — рендер + diff и `--check --diff`.
- Дерево переменных `ly.config` покрывает пользовательские значения прода;
  удалённые в ly 1.5.x опции из переменных убраны.

**Non-Goals:**

- Пиннинг версии ly в манифесте пакетов (формат `system/package-manifest`
  версий не поддерживает) — отдельный change.
- Перезапуск сервиса ly из роли (роль управляет только enabled-состоянием
  `ly@<tty>`/`getty@<tty>`); конфиг вступает в силу при следующем старте ly.
- Управление runtime-файлами (`save.txt`, `setup.sh`, `startup.sh`) —
  запрещено спекой `workstation/ly`.

## Decisions

### D1. Шаблон = точное зеркало production-конфига

Полная копия `/etc/ly/config.ini` с spc (структура, комментарии, порядок
опций как в bundled `res/config.ini` 1.5.0), где пользовательские значения
подставлены через `ly.config.*`, инфраструктурные — литералы.

Альтернативы:

- *Минимальный шаблон (только не-дефолтные ключи)* — отклонён: деплойный
  файл перестал бы совпадать с прода-конфигом, поведение зависело бы от
  встроенных дефолтов ly (которые, см. Context, расходятся с bundled-файлом),
  а check-diff стал бы зашумлённым.
- *Полная параметризация всех ~90 опций* — отклонён: шум в defaults/host_vars
  ради опций, которые никогда не меняются.

### D2. Источник значений — production-конфиг spc

Пользовательские значения установлены diff'ом прода с upstream
`res/config.ini` v1.5.0 (таблица ниже). Всё, что совпадает с дефолтами —
литералы шаблона.

| Опция | Дефолт 1.5.0 | Прод (значение роли) |
|---|---|---|
| animation | none | `matrix` |
| asterisk | `*` | `~` |
| bigclock | none | `en` |
| border_fg | 0x00FFFFFF | `0x0000FF00` |
| box_title | null | `spc.sheridan-home.ru` (override spc) |
| clear_password | false | `true` |
| clock | null | `%H:%M` |
| corner_top_left | shutdown,restart,britup,britdown,password battery binds | `password battery binds` |
| default_input | login | `password` |
| fg | 0x00FFFFFF | `0x0000FF00` |
| initial_info_text | null | `Welcome` |
| lang | en | `ru` |
| numlock | false | `true` |
| path | /usr/local/sbin:…:/sbin:/bin | `/sbin:/bin:…` (старый порядок, как в старом шаблоне) |

Комментарий над `corner_top_left` («Power-key hints … left out on purpose»)
сохраняется в шаблоне — он документирует намерение (наследие
`hide_key_hints = true`).

### D3. Новое дерево переменных

Отображение старого дерева в новое (`ly.config.*`, кроме `tty` и
`box_title`):

| Старый ключ | Новый ключ | Примечание |
|---|---|---|
| animation, clock, asterisk, clear_password, vi_mode, initial_info_text, blank_box, hide_borders, margin_box_h, margin_box_v, input_len, default_input, shutdown_key, restart_key, lang, numlock | без изменений | значения совпадают с прода |
| bigclock: true | `bigclock: en` | bool → enum; migrator мапит true → en, поведение сохранено |
| bg: 0 / fg: 3 / border_fg: 3 | `bg: "0x00000000"`, `fg: "0x0000FF00"`, `border_fg: "0x0000FF00"` | 8-color → 32-bit; зелёный сохранён |
| load: true, save: true | — (литерал `save_file_dir = /etc/ly` в шаблоне) | опции удалены в 1.5.0 |
| hide_key_hints: true | — (замещено `corner_*`) | |
| sleep_key, sleep_cmd | — | sleep_cmd был null (no-op), на проде не сохранён |
| shutdown_cmd, restart_cmd | — | встроены в ly 1.5.0; принято в прода-мердже |
| — (новый) | `corner_top_left`, `corner_top_right`, `corner_bottom_left`, `corner_bottom_right`, `full_color: true` | все четыре угла параметризуются (три равны дефолтам 1.5.0 — в духе старой роли, параметризовавшей полный набор пользовательских опций) |

`path` остаётся литералом шаблона (как в старом шаблоне), значение —
прода-порядок. `ly.tty` (systemd-юнит) и структура `ly.box_title`
(override хоста) сохраняются.

### D4. Комментарий-заголовок

Реликвия ручного слияния («# Merged 2026-12-19 …») заменяется однострочной
заметкой «файл управляется ролью ly» (решение оператора). Первый apply даёт
однострочный diff на spc — приемлемо, дальше идемпотентно.

### D5. Задачи роли и манифест пакетов не меняются

ebuild ly 1.5.0 по-прежнему ставит `ly@.service`, поэтому задачи
`systemd: ly@{{ ly.tty }} enabled` / `getty@{{ ly.tty }} disabled` и манифест
`x11-misc/ly` актуальны без правок.

## Risks / Trade-offs

- *Следующее обновление ly снова сломает формат* → сценарий спеки «Конфиг не
  отстаёт от установленного ly» + check-прогон роняет drift; пиннинг версии —
  отдельный change (Non-Goal здесь).
- *Первый apply перезаписывает прод-конфиг* → до apply: побайтовый diff
  рендера с production-конфигом (ожидается только заголовок) и бэкап
  `/etc/ly/config.ini` на хосте; apply — только с разрешения оператора.
- *Конфиг не применяется до перезапуска ly* → роль ly не перезапускает
  (Non-Goal); при необходимости оператор перезапускает юнит вручную.
- *Спецсимволы в значениях (`%H:%M`, `~`, кавычки в углах)* → рендер-тест
  до apply (Migration Plan шаг 2).

## Migration Plan

1. Переписать `config.ini.j2`, `defaults/main.yaml`, `host_vars/spc/ly.yaml`.
2. Рендер-тест: отрендерить шаблон переменными spc и diff'нуть с
   production-конфигом — ожидается расхождение только в строке заголовка.
3. `ansible-playbook deploy-linux-workstations.yaml --check --diff --limit spc --tags ly`
   — diff конфига = заголовок, systemd-задачи без изменений; доложить
   оператору.
4. Apply — только с явного разрешения оператора; перед apply — бэкап
   `/etc/ly/config.ini` на хосте.
5. Пост-проверка: повторный `--check` — пустой diff; `ly@tty11` enabled.

Откат: восстановление бэкапа `/etc/ly/config.ini` на хосте. `git revert` +
apply старого шаблона НЕ является безопасным откатом — старый формат
мигрируется ly 1.5.0 с потерями (8-цветный режим, потеря углов).