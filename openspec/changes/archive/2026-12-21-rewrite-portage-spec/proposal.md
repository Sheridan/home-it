# Proposal

## Why

Шаг #3 плана LLM-миграции (TODO.md). После change'а `package-manifest` (шаг #2) spec
`system/portage` описывает то, чего в системе больше нет или что уходит под управление
mcp-gentoo: 4 требования мандатуют удалённый модуль `portage_package` (установка атомов,
package.use-дельта, check_mode установки, логи emerge —- это known temporary разрыв spec/код,
осознанно принятый в proposal шага #2 и закрываемый этим change'ем), а 5 требований
мандатуют рендер make.conf/глобального USE/таргетов/layman/CPU_FLAGS_X86 ролью `portage` —
этот домен по целевой картине ведёт MCP, репозиторий хранит манифест, Ansible остаётся
read-only детектором. Спеку нужно привести в соответствие с фактическим разделением
ответственности.

## What Changes

- **BREAKING (spec)** — из `system/portage` снимаются 9 требований:
  - рендер portage-конфига ролью: «make.conf полностью выводится из данных репозитория»,
    «Глобальные USE-флаги соответствуют собранной системе», «Актуальные списки таргетов»,
    «CPU_FLAGS_X86 без токенов архитектуры», «Layman не используется» (частично: удаление
    layman уже покрыто записью `state: absent` в манифесте — spec `system/package-manifest`);
  - установка пакетов через `portage_package`: «Установка пакета по атому инкапсулирована
    в модуле», «package.use содержит только дельту», «Идемпотентность и check_mode установки»,
    «Пер-атомный лог сбоя emerge» — модуль и задачи установки физически удалены в шаге #2.
- **Purpose `system/portage` переписывается** под новое разделение ответственности:
  portage-конфиг (make.conf, глобальный USE, repos.conf, package.*) ведёт mcp-gentoo (LLM,
  по разрешению оператора); репозиторий = манифест пакетов (`system/package-manifest`);
  Ansible = read-only проверка установленности модуём `portage_state`.
- **Остаются без изменений 2 требования** — контракт модуля `portage_state` («Проверка
  состояния пакета инкапсулирована в модуле portage_state», «Проверка read-only и нативна
  в check_mode»): это и есть «Ansible = проверка» в новой картине.
- **Новых требований не вводится**: enforcement-требование «Ansible не управляет
  portage-конфигом» не добавляется, пока роль `portage` физически рендерит make.conf
  (переезд рендера на MCP — отдельный будущий change; до тех пор владение конфигурацией
  зафиксировано в Purpose как целевая картина, по образцу шага #2).
- **Код и хосты не затрагиваются**: change только spec-ный (дельта + прямая правка Purpose
  основного spec'а; CLI не применяет Purpose из дельты для существующих capability).

## Capabilities

### New Capabilities

- нет.

### Modified Capabilities

- `system/portage`: снимаются 9 требований (рендер portage-конфига — 5; установка пакетов
  через `portage_package` — 4); переписывается Purpose; 2 требования контракта
  `portage_state` остаются. Дельта — только REMOVED-секция.

## Impact

- **Файлы**: `openspec/specs/system/portage/spec.md` (Purpose — прямая правка; 11 → 2
  требования после синка при архивации); дельта в этом change'е.
- **Код**: нет. Роль `portage` (рендер make.conf, package.license, repos.conf,
  `cpuid2cpuflags`) не меняется — её future-судьба (снос рендера при переезде на MCP)
  вне scope этого change'а и шагов #1–#5 плана.
- **Хосты**: нет (spec-only; жёсткое правило check-only периода не нарушается).
- **Связанные спеки не меняются**: `system/package-manifest` (манифест и проверка — его
  домен), `inventory/merged-vars` (плагин сносится на шаге #4).
- **Известный остаток, принятый отдельно**: spec `workstation/hyprland` содержит
  устаревшее требование «роль SHALL устанавливать пакет hyprland-plugin/hy3 механизмом
  установки пакетов роли portage» (роль теперь только проверяет) — по решению оператора
  правится отдельно, не в этом change'е.
- **Проверка**: `openspec validate rewrite-portage-spec`; после архивации —
  `openspec show system/portage --type spec` (2 требования, новый Purpose).