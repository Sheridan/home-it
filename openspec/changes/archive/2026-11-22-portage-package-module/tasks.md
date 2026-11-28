# Tasks

## 1. Модуль: скелет и чистые функции

- [x] 1.1 Создать `library/portage_package.py`: DOCUMENTATION/EXAMPLES/RETURN, `argument_spec` (`name`, `state` present/absent, `unstable`, `use_enabled`, `use_disabled`, `x86_as_amd64`, `newuse=yes`, `update=yes`), `supports_check_mode=True`; проверить: `ansible-doc -M library portage_package` печатает документацию без ошибок.
- [x] 1.2 Чистые функции: `use_line(name, enabled, disabled)`, `keyword_line(name, unstable, x86_as_amd64, arch)` (форматы и условия — design.md §4), `atom_log_path(name)`, `match_regexp(name)`; покрыть `tests/test_portage_package.py` (unittest, импорт по пути как `tests/test_secret_policy.py`) форматами строк (`-a -b c d`, `~amd64`, `amd64`, «только name») и путём лога; проверить: `python3 -m unittest tests.test_portage_package -v` зелёные.
- [x] 1.3 Чистая функция `use_delta(enabled, disabled, global_use)` → `(disabled_kept, enabled_kept)`: включённый глобально и запрошенный enabled — отбрасывается; запрошенный disabled при глобально включённом — остаётся (`-flag`); незапрошенный флаг не упоминается; пустые списки на входе обеих групп → строки атома нет (дальше `use_line` форматирует только оставшиеся); покрыть unit-тестами все четыре комбинации флаг×запрос + пустую дельту; проверить: тесты зелёные.

## 2. Модуль: файлы package.use / package.accept_keywords

- [x] 2.1 Создание каталогов `package.use`, `package.accept_keywords`, `package.mask` не трогаем — только первые два (owner `portage`), uid/gid параметром для тестируемости; проверить: unit-тест в tmpfs — каталоги создаются, повторный вызов не меняет режим/владелец-вызов.
- [x] 2.2 `ensure_atom_line(path, line, regexp)` — создать файл (owner `portage`, 0644), заменить первую совпадающую строку, удалить последующие дубликаты; `remove_atom_lines(path, regexp)`; возврат «изменено» только при реальном отличии; в check_mode — не писать, вернуть намерение; unit-тесты: идемпотентность второго вызова, удаление leftover-строк, отсутствие файла — no-op; проверить: те же тесты зелёные.

## 3. Модуль: emerge и логи

- [x] 3.1 Запрос состояния атома через vdb (`portage.dbapi.vartree`, как в `community.general.portage`); merge/unmerge через `emerge --ask=n` с `--newuse --update`, `--pretend` в check_mode, `changed` по выводу `> Emerging (binary )?\(1 of`; проверить: ad-hoc `ansible <gentoo-хост> -m portage_package -a "name=<уже установленный пакет>" --check --diff --limit <хост>` даёт `changed=false`.
- [x] 3.2 Логи: при rc!=0 — полный stdout/stderr в `/var/log/portage/ansible/<cat>_<name>.log`, затем `fail_json` с путём и `changed=<были ли изменения файлов раньше>`; при успехе — удалить лог атома (на `changed` не влияет); unit-тест helper-функций write/clean на tmpfs; проверить: тесты зелёные.
- [x] 3.3 Эффективный глобальный USE: один запрос `portageq envvar USE` за выполнение модуля, фолбэк при ошибке — пустое множество (все флаги пишутся явно); проверить: ad-hoc `ansible <gentoo-хост> -m command -a "portageq envvar USE" --limit <хост>` непустой; в unit-тестах 1.3 глобальный USE инжектируется множеством.
- [x] 3.4 Собрать main-поток: каталоги → глобальный USE → `use_delta` → use-строка (пустая дельта — удалить строку атома) → keyword-строка → vdb-запрос → emerge → логи; семантика `changed` из design.md §5; проверить: `--check --diff` ad-hoc на unset-атоме показывает намерения (файлы+emerge) без side-effect; ad-hoc на атоме с флагом из глобального USE — в намерении строки package.use без этого флага.

## 4. Интеграция роли и проверка на хосте

- [x] 4.1 Переписать `roles/portage/tasks/install_package.yaml`: один таск `portage_package` с отображением словаря `package` в аргументы; убрать `include_tasks: prepare_portage.yaml` и `ignore_errors: ansible_check_mode`; проверить: `ansible-playbook <плейбук> --limit <gentoo-хост> --tags packages --list-tasks` показывает один таск вместо семи.
- [x] 4.2 Прогон `--check --diff` на одном gentoo-хосте (`--limit <хост> --tags packages`): намерения модуля совпадают с текущим содержимым `package.use`/`package.accept_keywords`, неожиданных изменений нет.
- [x] 4.3 Реальный прогон на том же хосте (с разрешения пользователя), затем повторный прогон: `changed=0` по таску установки пакетов (сценарии спеки «Повторный прогон», «Проверка без изменений»).
- [x] 4.4 Прогнать полный набор тестов: `python3 -m unittest discover -s tests -v` — зелёный.

## Workflow follow-up

- Раскатка на остальные gentoo-хосты — обычным деплоем (`--limit` по группам), по мере готовности пользователя.
- После завершения — `openspec-archive-change` для `portage-package-module` (синк дельты в `openspec/specs/system/portage/spec.md`).
