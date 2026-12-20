# Tasks

## 1. Каркас модуля и чистые функции сравнения

- [x] 1.1 Создать `library/portage_state.py`: каркас `AnsibleModule` (argument_spec: `name`,
  `state` (present/absent), `use_enabled`, `use_disabled`, `unstable`, `x86_as_amd64`;
  `supports_check_mode=True`) + валидные строки DOCUMENTATION/EXAMPLES/RETURN.
  Проверка: `python3 -m py_compile library/portage_state.py` проходит; документация рендерится
  (`ansible-doc -M library portage_state`).
- [x] 1.2 Реализовать чистые функции: перенести `host_arch`/`keyword_line`/`match_regexp` из
  `portage_package`; добавить `use_drift(built_use, enabled, disabled)` → `missing_enabled`/
  `present_disabled`, `keyword_ok(installed_keywords, expected)` и агрегацию `build_report(...)`
  в `matches`/`drift[]`. Проверка: функции импортируются из модуля и не имеют side-effect (чистые).
- [x] 1.3 Добавить `tests/test_portage_state.py` на чистые функции: USE-drift (не хватает
  включённого / присутствует запрещённый), keyword-drift, ожидаемый keyword для
  `unstable`/`x86_as_amd64`/архитектуры, агрегация отчёта.
  Проверка: `python3 -m unittest tests.test_portage_state -v` проходит.

## 2. Доступ к vdb и поток модуля (с mock-тестами)

- [x] 2.1 Реализовать доступ к vdb (`vartree.match`, `aux_get(cpv, ['USE','KEYWORDS'])`) с guard
  импорта (понятная ошибка при отсутствии portage) и основной поток: параметры → vdb → чистые
  функции → структурированный отчёт (`matches`, `installed`, `version`, `built_use`, `use_drift`,
  `keyword_expected`, `installed_keywords`, `drift[]`, `msg`).
  Проверка: на mock-`vartree` поток возвращает корректный отчёт.
- [x] 2.2 Добавить mock-тесты потока модуля: соответствие / не установлен (`present`) / USE-drift /
  keyword-drift / absent-но-установлен / read-only (нет вызовов записи) / объявлен
  `supports_check_mode`. Проверка: `python3 -m unittest tests.test_portage_state -v` проходит
  (включая тесты потока).

## Workflow follow-up

- Живая проверка модуля на Gentoo-хосте (выполнение под `--check`, отсутствие skipped) — при
  подключении в шаге #2 (`package-manifest`); на этом шаге модуль никуда не вызывается.
- Заархивировать change после реализации и ревью (`openspec archive add-portage-state-module`).