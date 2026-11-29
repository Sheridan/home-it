# Tasks

## 1. Убрать устаревший ключ из шаблона

- [x] 1.1 В `roles/flameshot/templates/home/flameshot.ini.j2` удалить строку `useGrimAdapter=true`. Проверка: `grep -c useGrimAdapter roles/flameshot/templates/home/flameshot.ini.j2` → 0; остальные строки шаблона не изменены (`git diff` показывает удаление одной строки).
- [x] 1.2 Прогнать роль точечно: `ansible-playbook deploy-linux-workstations.yaml --limit spc --tags flameshot`; повторный прогон `--check --diff` даёт changed=0. Проверка: `~/.config/flameshot/flameshot.ini` без `useGrimAdapter`, остальные значения (цвета темы, savePath, `[Shortcuts]`) на месте.

## 2. Визуальная верификация

- [x] 2.1 `pkill -x flameshot; flameshot config` (или запуск через Print): окно «Resolve configuration errors» не появляется; окно конфигурации открывается сразу. Проверка — скриншот `grim` или наблюдение в сессии.

## 3. Фиксация результата

- [x] 3.1 Закоммитить правку шаблона и артефакты change. Проверка: `python3 -m tests.test_secret_policy` проходит; в коммите только `flameshot.ini.j2` и каталог change.
