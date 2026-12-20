# Spec Delta

## REMOVED Requirements

### Requirement: make.conf полностью выводится из данных репозитория
**Reason**: Домен portage-конфига (make.conf) по плану LLM-миграции переходит к
mcp-gentoo (LLM, по разрешению оператора): «make.conf / глобальный USE / portage-конфиг —
тоже через MCP». Роль `portage` физически продолжает рендерить make.conf только как
переходное состояние до переезда на MCP; spec больше не должен мандатовать этот рендер.
**Migration**: Снос задач рендера из роли `portage` — отдельный будущий change (когда
mcp-gentoo развёрнут на хостах); источник правды для конфигурации — repo-манифест пакетов
(spec `system/package-manifest`). До этого момента задачи роли не меняются.

### Requirement: Глобальные USE-флаги соответствуют собранной системе
**Reason**: Глобальный `USE` — часть portage-конфига, домен mcp-gentoo. Сверка «требуемый
USE против фактически собранного» уже выполняется модулем `portage_state` (устаревшие
сборки определяются как drift) — это требование остаётся в данном spec.
**Migration**: Ведение глобального USE — через MCP; детектирование расхождения —
требованиями «Проверка состояния пакета инкапсулирована в модуле portage_state» (этот
spec) и манифестом `system/package-manifest`.

### Requirement: Актуальные списки таргетов
**Reason**: `PYTHON_TARGETS`/`PYTHON_SINGLE_TARGET`, `RUBY_TARGETS`, `PERL_FEATURES`,
`GUILE_SINGLE_TARGET`, `LLVM_TARGETS` — переменные make.conf, домен mcp-gentoo.
**Migration**: Как у требования «make.conf полностью выводится из данных репозитория»:
данные таргетов в defaults роли `portage` хранятся до сноса рендера отдельным change'ом.

### Requirement: Layman не используется
**Reason**: Удаление layman уже покрыто манифестом пакетов — запись
`{ name: app-portage/layman, state: absent }` в `packages` роли `portage` проверяется
модулем `portage_state` (spec `system/package-manifest`). Домен подключения оверлеев
(`eselect-repository`/repos.conf) — часть portage-конфига, переходит к MCP.
**Migration**: Проверка отсутствия layman — через манифест (`system/package-manifest`);
управление repos.conf/оверлеями — через mcp-gentoo после его развёртывания.

### Requirement: CPU_FLAGS_X86 без токенов архитектуры
**Reason**: `CPU_FLAGS_X86` — переменная make.conf, домен mcp-gentoo; вычисление
(`cpuid2cpuflags` в задачах роли) — часть рендера, подлежащая сносу при переезде на MCP.
**Migration**: Как у требования «make.conf полностью выводится из данных репозитория».

### Requirement: Установка пакета по атому инкапсулирована в модуле
**Reason**: Модуль `library/portage_package.py` и задача `roles/portage/tasks/install_package.yaml`
удалены в change'е `package-manifest` (шаг #2 плана LLM-миграции): установка и починка
пакетов выполняется только через mcp-gentoo (LLM) с разрешения оператора. Требование
описывало удалённый код (известный временный разрыв spec/код, зафиксированный в proposal
шага #2).
**Migration**: Spec `system/package-manifest` («Ansible — детектор состояния пакетов, не
установщик»); установка/починка — через mcp-gentoo.

### Requirement: package.use содержит только дельту к эффективному USE
**Reason**: Запись строк в `/etc/portage/package.use` была работой удалённого модуля
`portage_package`; per-атомный USE теперь задаётся записями манифеста (`use.enabled`/
`use.disabled`) и сверяется с фактически собранным USE модулем `portage_state`.
**Migration**: Манифест пакетов (`system/package-manifest`); drift собранного USE —
требованием «Проверка состояния пакета инкапсулирована в модуле portage_state» (этот spec).

### Requirement: Идемпотентность и нативный check_mode установки пакета
**Reason**: Модуль установки удалён (см. выше). Остающийся модуль `portage_state`
read-only и нативно поддерживает check_mode — это покрыто требованием, которое
остаётся в данном spec.
**Migration**: Требование «Проверка read-only и нативна в check_mode» (этот spec) и
spec `system/package-manifest` (семантика проверок: drift роняет прогон).

### Requirement: Пер-атомный лог сбоя emerge
**Reason**: Логи сбоя `emerge` были работой удалённого модуля `portage_package`
(`/var/log/portage/ansible/<category>_<name>.log`); сборка и починка пакетов теперь
происходят в workflow mcp-gentoo, где аудит ведётся через session journal.
**Migration**: Аудит пакетных операций — через mcp-gentoo (правила LLM-workflow, шаг #5
плана в TODO.md); при инцидентах до развёртывания MCP — ручные прогоны оператором.