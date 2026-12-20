# Design

## Context

Мотив — в proposal.md. Ограничивающие факты:

- Шаги #1–#2 плана LLM-миграции завершены: `library/portage_state.py` жив, установочный
  путь (`portage_package.py`, `install_package.yaml`, ~42 consumer-задачи) удалён, манифест
  и проверки работают (spec `system/package-manifest`, 5 требований).
- Spec `system/portage` содержит 11 требований: 9 мандатуют рендер portage-конфига или
  удалённый `portage_package`; 2 — контракт `portage_state` (добавлены шагом #1).
- Роль `portage` физически продолжает рендерить make.conf/package.license/repos.conf и
  считать CPU_FLAGS_X86 (`roles/portage/tasks/main.yaml`); по design D2 change'а
  `package-manifest` рендер НЕ трогают до переезда на MCP. mcp-gentoo на хостах не
  развёрнут; период переделки — только `--check`/read-only на хосты.
- CLI (проверено по поведению `openspec` 2.4.1): для существующей capability секция
  `## Purpose` в дельте игнорируется — Purpose правится только прямой правкой
  `openspec/specs/system/portage/spec.md`; REMOVED-требования обязаны содержать
  **Reason** и **Migration**; при архивации синк перестраивает раздел Requirements,
  Purpose основного spec'а сохраняет.

## Goals / Non-Goals

**Goals:**

- Spec `system/portage` описывает фактическое разделение ответственности:
  portage-конфиг → MCP; repo → манифест; Ansible → read-only проверка (`portage_state`).
- Дельта без MODIFIED/ADDED-шума: 9 × REMOVED с точными заголовками и переносом
  ссылок «где это живёт теперь».
- Purpose обновлён прямой правкой с готовым текстом (mechanical apply).

**Non-Goals:**

- Код ролей/модулей не меняется (рендер make.conf, `cpuid2cpuflags`, logrotate —
  как есть; их снос — future change при переезде на MCP).
- Новых требований не вводится (enforcement «Ansible не управляет portage-конфигом» —
  после развёртывания MCP; см. D4).
- Спеки `system/package-manifest`, `inventory/merged-vars`, `workstation/hyprland`
  не меняются (устаревшее требование hyprland — отдельно, решение оператора).
- Хосты не затрагиваются (spec-only; правило check-only периода соблюдается
  тривиально — прогонов на хосты нет вовсе).

## Decisions

### D1. Scope — только spec; код роли не трогаем

Change removes 9 требований из spec, но НЕ удаляет соответствующие задачи роли
(рендер make.conf и пр.). Удаление рендера возможно только когда mcp-gentoo реально
принимает конфигурацию: до этого момента удаление оставит make.conf бесхозным
(никак не обновляемым ни Ansible, ни MCP) — регрессия в период, когда apply и так
запрещён, но после — нет.

*Альтернатива:* удалить рендер в этом же change'е — отвергнуто: MCP не развёрнут,
«снять spec-требование» ≠ «снести код» (явная формулировка design D2 шага #2:
рендер НЕ трогаем, переезд на MCP — отдельные шаги).

### D2. Purpose — прямая правка основного spec'а, до архивации

CLI игнорирует `## Purpose` в дельте существующей capability и предлагает править
`openspec/specs/system/portage/spec.md` напрямую. Порядок: правка Purpose выполняется
на этапе apply (до архивации), затем архив синкает REMOVED-секцию дельты и сохраняет
уже новый Purpose. Готовый текст — в tasks.md (чтобы apply был mechanical).

Новый Purpose фиксирует целевое владение конфигурацией (MCP) как описание домена —
тот же паттерн, что в spec `system/package-manifest` («установка и починка — через
mcp-gentoo»), написанном до развёртывания MCP. Переходное состояние (роль ещё рендерит
make.conf) в Purpose не описывается — оно задокументировано здесь и в proposal.

### D3. Два требования `portage_state` остаются в `system/portage` без изменений

Контракт модуля (что проверяет: installed/built USE/keyword; read-only; нативный
check_mode) — portage-предметная область, естественный дом для него — `system/portage`.
Граница с `system/package-manifest` чистая и не пересекается: там — структура
манифеста и оркестрация проверок (play.yaml, per-role, drift роняет прогон), здесь —
поведение самого модуля. Формулировки требований самодостаточны и не ссылаются на
удаляемое — MODIFIED не нужен.

*Альтернатива:* перенести оба требования в `system/package-manifest` (одна точка про
пакеты) — отвергнуто: TODO #3 явно говорит «оставить/адаптировать» в `system/portage`;
перенос = REMOVED+ADDED-шум без изменения поведения; capability `system/portage`
не подлежит retirement (в спеке остаётся содержание).

### D4. Новых SHALL-требований не добавляем

Требование вида «Ansible SHALL NOT рендерить/изменять portage-конфиг» нарушалось бы
кодом роли же сразу (make.conf, package.license, repos.conf рендерятся сейчас) — spec
не должен описывать поведение, которого нет. Владение конфигурацией фиксируется в
Purpose (D2); enforcement-требование и снос рендера появятся вместе в future change
при переезде на MCP. Аналогично не дублируем из `system/package-manifest` требования
про манифест и «детектор, не установщик» — это его домен.

### D5. Формат дельты: только REMOVED, с переносом ссылок в Migration

Каждое из 9 требований: точный заголовок из основного spec'а (сверено посимвольно),
**Reason** (почему снято: домен MCP / модуль удалён в #2) и **Migration** (где поведение
живёт теперь: `system/package-manifest`, оставшиеся требования этого spec'а, либо
future MCP-change). Сценарии удаляемых требований не переиспользуются и не
переезжают — проверяемое поведение (USE/keyword/installed) уже покрыто оставшимися
требованиями контракта `portage_state`.

## Risks / Trade-offs

- [Purpose говорит «конфиг ведёт MCP», код роли всё ещё рендерит make.conf] →
  Принятый переходный разрыв (зеркальный разрыву из шага #2, но в другую сторону:
  spec больше не *мандатует* рендер — противоречия коду нет, есть отсутствие
  мандата). Закрывается future change'ом переезда на MCP; зафиксировано в D1/D2.
- [Читатель spec'а решит, что Ansible «по правилам» не должен трогать portage-конфиг, и
  удалит рендер роли раньше времени] → Purpose — описание домена, не требование;
  в design (этот документ) и proposal явно сказано: снос рендера — отдельный
  future change после развёртывания MCP.
- [Потеря трекинга future-шага «снос рендера make.conf»] → шага нет в явном виде в
  TODO.md (шаги #1–#5 его не покрывают); вынесено в Open Questions — предложение
  дописать шаг в TODO при архивации этого change'а.
- [После синка в спеке останется 2 требования — validate/архивация могут ругаться
  на «тонкую» capability] → Это не retirement-случай: содержание есть (контракт модуля),
  capability не удаляется; `openspec validate` после архивации — в tasks.

## Migration Plan

1. **Planning (этот change)**: proposal → дельта `specs/system/portage/spec.md`
   (9 × REMOVED) → design → tasks; `openspec validate rewrite-portage-spec`.
2. **Apply**: прямая правка Purpose в
   `openspec/specs/system/portage/spec.md` (текст в tasks.md); повторный validate.
3. **Housekeeping**: отметить в TODO.md шаг #3 `[x]` (и заодно #1 — выполнен,
   чекбокс потерян); при согласии оператора — дописать в TODO future-шаг
   «MCP-миграция portage-конфига / снос рендера» (см. Open Questions).
4. **Archive** (`openspec-archive-change`): синк дельты (9 требований снимаются),
   Purpose сохраняется; проверка: `openspec show system/portage --type spec` —
   2 требования, новый Purpose; `openspec list --specs` — capability на месте.

**Rollback**: git-revert — change spec-only, состояние хостов и код не затрагивались,
откатывать на хостах нечего.

## Open Questions

- **Где трекать future change «переезд portage-конфига на MCP + снос рендера роли»**:
  в TODO.md нет явного шага после #5 (целевая картина его описывает, bootstrap
  mcp-gentoo — открытый вопрос). Не влияет на spec/подход/задачи этого change'а —
  решается отдельной правкой TODO (предложение: добавить шаг #6 либо фиксировать
  при архивации).