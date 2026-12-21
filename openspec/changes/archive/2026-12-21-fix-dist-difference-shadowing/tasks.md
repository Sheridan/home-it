# Tasks

Правило периода: любые прогоны по хостам — только `--check`/read-only
(`--syntax-check`, ad-hoc debug, temp-пробы через `delegate_to localhost` или
debug-задачи с `--limit`). Порядок — design.md D4–D7.

## 1. Консолидация

- [x] 1.1 Создать `group_vars/all/dist_difference.yaml`: объединение поддеревьев
  `nginx` и `node_exporter` из двух defaults **дословно** (значения map
  `Ubuntu/Debian/Gentoo` без изменений), с комментарием-источником по образцу
  `group_vars/all/tor.yaml`. Verify: `python3 -c "import yaml; d=yaml.safe_load(open('group_vars/all/dist_difference.yaml')); assert set(d['dist_difference']) == {'nginx','node_exporter'}"`;
  значения под-ключей совпадают с defaults-оригиналами (diff против
  `git show HEAD:roles/nginx/defaults/main.yaml` / `roles/node_exporter/defaults/main.yaml`).
- [x] 1.2 Удалить блок `dist_difference` из `roles/nginx/defaults/main.yaml` и
  `roles/node_exporter/defaults/main.yaml` (остальное не трогать).
  Verify: `grep -rn "dist_difference" roles/*/defaults/` пуст;
  `ansible-playbook deploy-gate.yaml --syntax-check` и остальные deploy-*.yaml — green.

## 2. Потребители (проверка, без правок)

- [x] 2.1 Grep-потребителей: `grep -rn "dist_difference" roles/ group_vars/ host_vars/` —
  только `group_vars/all/dist_difference.yaml` (объявление) и чтения
  `.nginx.user` / `.node_exporter.{user,binary_path}` в nginx, node_exporter,
  cameras_site. Verify: ни одного чтения другого под-ключа; ни одного
  `hostvars[...]`-чтения `dist_difference`.

## 3. Тест

- [x] 3.1 В `tests/test_vars_layout.py` добавить часть 4 (класс
  `TestDistDifferenceSingleSource`): (а) `dist_difference` найден ровно в одном
  файле — `group_vars/all/dist_difference.yaml`; (б) отсутствует в defaults всех
  `roles/*/defaults/main.yaml`; (в) под-ключи `nginx.user` и
  `node_exporter.{user,binary_path}` присутствуют с map по дистрибутивам.
  Verify: `python3 -m unittest tests.test_vars_layout -v` — green; тест падает
  при временном возврате блока в любой из defaults (проверка чувствительности).

## 4. Гейт (read-only)

- [x] 4.1 Temp-проба резолвинга (design D6): плейбук с ролями
  `[nginx, node_exporter, <reader-debug>]` и полный список deploy-gate +
  reader-задача; до правки — зависимости от порядка зафиксированы (design D2),
  после — оба варианта показывают консолидованное значение (оба под-ключа).
  Temp-файлы удалить после пробы. Verify: вывод проб сохранён в отчёт задачи.
- [x] 4.2 `ansible-playbook deploy-gate.yaml --check --limit gate --tags
  nginx,node_exporter,cameras_site` — failed=0 (до и после — идентично, т.к.
  значения не меняются). Verify: PLAY RECAP failed=0.
- [x] 4.3 `python3 -m unittest discover -s tests` — green;
  `python3 -m tests.test_secret_policy` — exit 0;
  `openspec validate fix-dist-difference-shadowing` — valid.

## 5. Удаление cameras_site (решение оператора при выполнении 4.2, design D8)

- [x] 5.1 Удалить роль `roles/cameras_site/` и её строку из `deploy-gate.yaml`
  (существовавшее падение `--check` с tags cameras_site: на gate нет юнитов
  `stream-to-m3u8-*`); убрать упоминания роли-читателя из комментариев
  `group_vars/all/dist_difference.yaml` и `tests/test_vars_layout.py`; повторить 4.2
  исходной командой — `PLAY RECAP failed=0`; обновить артефакты
  (proposal/design/spec/probe-report).
