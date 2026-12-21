# Tasks

## 1. Шаблон конфига

- [x] 1.1 Переписать `roles/ly/templates/etc/ly/config.ini.j2` как зеркало
      production-конфига ly 1.5.0 (D1–D4): структура и комментарии bundled
      `res/config.ini` v1.5.0 с подменёнными ebuild'ом путями (`/usr`,
      `/etc`), пользовательские значения из таблицы D2 через `ly.config.*` /
      `ly.box_title`, инфраструктурные значения — литералы, заголовок —
      заметка «файл управляется ролью ly». Проверка:
      `grep -nE '^(load|save|hide_key_hints|sleep_key|sleep_cmd|shutdown_cmd|restart_cmd|tty|console_dev|wayland_cmd|x_cmd_setup|mcookie_cmd|min_refresh_delta|max_(desktop|login|password)_len) ' roles/ly/templates/etc/ly/config.ini.j2`
      пуст (удалённых опций в шаблоне нет).

## 2. Переменные роли

- [x] 2.1 Обновить `roles/ly/defaults/main.yaml` по таблице D3: убрать
      `load`, `save`, `hide_key_hints`, `sleep_key`, `sleep_cmd`,
      `shutdown_cmd`, `restart_cmd`; `bigclock: en`; цвета
      `bg: "0x00000000"`, `fg: "0x0000FF00"`, `border_fg: "0x0000FF00"`;
      добавить четыре `corner_*` и `full_color: true`; манифест `packages`
      не трогать. Проверка: YAML парсится
      (`python3 -c "import yaml; yaml.safe_load(open('roles/ly/defaults/main.yaml'))"`),
      дерево соответствует D3; фактический рендер шаблона с этими
      переменными подтверждается check-прогоном задачи 3.1.
- [x] 2.2 Обновить `host_vars/spc/ly.yaml` (полное дерево D7/P3): те же
      значения, что в defaults, + оверрайд `box_title: spc.sheridan-home.ru`,
      `tty: tty11`. Проверка: `ansible spc -m debug -a "var=ly"` печатает
      новое дерево без старых ключей и с `box_title: spc.sheridan-home.ru`.

## 3. Проверка на spc (read-only)

- [x] 3.1 Рендер-тест: `ansible-playbook
      deploy-linux-workstations.yaml --check --diff --limit spc --tags ly` —
      diff `/etc/ly/config.ini` содержит только строку заголовка (значение
      из таблицы D2 и формат 1.5.x совпадают с прода), systemd-задачи
      (`ly@tty11` enabled, `getty@tty11` disabled) без изменений; прогон
      не падает на проверке пакета. Результат доложить оператору (правило
      check-first, AGENTS.md).

## 4. Apply (только с явного разрешения оператора)

- [x] 4.1 До apply: бэкап `/etc/ly/config.ini` на spc (ad-hoc `command: cp
      /etc/ly/config.ini /etc/ly/config.ini.pre-ly-role.bak`) — мутация на
      хосте, выполняется только вместе с разрешением на apply. Затем
      `ansible-playbook deploy-linux-workstations.yaml --limit spc --tags ly`.
      Проверка: плейбук завершается успешно, задача конфига — changed.
- [x] 4.2 Пост-проверка: повторный
      `ansible-playbook deploy-linux-workstations.yaml --check --diff --limit spc --tags ly`
      — diff конфига пуст (идемпотентность); `ansible spc -m shell -a
      "systemctl is-enabled ly@tty11 getty@tty11"` — `enabled` /
      `disabled`. При необходимости оператор перезапускает `ly@tty11`
      вручную (роль сервис не перезапускает — Non-Goal).

## Workflow follow-up

- Заархивить change после проверки и ревью (`openspec archive
  update-ly-config-1-5`), убедившись, что дельта спеки `workstation/ly`
  синхронизирована в основную спеку.
- Отдельный change при необходимости: пиннинг версии ly в манифесте пакетов
  (защита от повторного тихого слома формата при обновлении ly).