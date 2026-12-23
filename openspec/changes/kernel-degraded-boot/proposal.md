# Proposal

> Источник: Workflow follow-up change `kernel-update-automation` (запись
> «degraded-boot уязвимость», найдено при diag T5 2026-12-23; решение оператора
> 2026-12-23 — «записать и идти дальше», отдельная работа).

## Why

Прод-хост с мёртвым/отвязанным диском btrfs-пула **не загрузится** после ребута —
две независимые стены (детали diag 2026-12-23, заметка в tasks.md 5.5 оригинала):

1. **Стена-1 (degraded-вариант)**: правило готовности btrfs честно возвращает
   «не готов» (диска физически нет) → `SYSTEMD_READY=0` sticky → device-unit пула
   не plug'ится → вечный hang без emergency-фолбэка (`JobTimeoutSec=infinity`).
   Фикс `70-btrfs-recheck.rules` (commit `797a09b`) закрывает гонку здорового пула,
   но degraded-кейс не чинит — чек там просто правдиво не готов.
2. **Стена-2**: `rootflags=subvol=root` без `degraded` → degraded btrfs mount
   падает (`open_ctree failed: -2`); dracut флаг сам не добавляет. Добавление
   `degraded` в rootflags проверено на хосте безвредным для целой ФС, но не
   применено.

Сценарий T5 матрицы полигона детерминированно красный (блокирован обеими стенами).
Зелёная матрица-минус-T5 достигнута (предусловие миграции ai), но уязвимость на
живых хостах остаётся: любой отказ диска пула = хост не поднимется после ребута.

## What Changes

- GRUB-цепочка (генерируемый cfg): записи несут `rootflags` с `degraded`
  (безвреден для целой ФС — проверено); закрытие стены-2.
- Cmdline-флаг + udev override-правило через `IMPORT{cmdline}`: в degraded-режиме
  переопределить логику готовности пула для device-unit (закрытие стены-1).
- `rd.timeout=<N>`: остаточное ожидание устройств конвертируется в чистый отказ
  («Timed out waiting for device» → emergency + rdsosreport) вместо вечного hang.
- Полигон: сценарий T5 зелёный (деgraded-пул → загрузка); регресс T1–T4/T6/T8
  и защита здорового пула от гонки (Wall-1) не сломаны.
- Роль kernel: доставка механизма на хосты (шаблон grub cfg, udev-правило,
  dracut/cmdline) — выкатка на хосты в рамках rollout-changes.
- BREAKING: нет — штатная загрузка не меняется (флаги безвредны для целого пула).

## Capabilities

### Modified Capabilities
- `system/boot-layout`: новое требование — degraded-загрузка пула или чистый отказ
  (никогда вечный hang); механизм: rootflags `degraded` + cmdline-override +
  `rd.timeout`. Дельта ADDED: требование мержится в `system/boot-layout` при
  архивации этого change (база появится в main-спеках после архивации
  `kernel-update-automation`).

Сценарий T5 матрицы (`tests/qemu-testbed`) уже специфицирован в
`kernel-update-automation` — этот change его **доводит до зелёного состояния**
(task-работа, без новой дельты спек того требования). Change НЕ объявляет
skip_specs: поведение системы расширяется.

## Impact

- Хосты (ai/spc/gate/eee-linux): после выкатки роли — устойчивость к отказу диска
  пула; выкатка/coординация с `kernel-update-rollout-*`.
- Репозиторий: `roles/kernel` (шаблон grub cfg, udev-правило, dracut-конфиг),
  `tests/qemu` (T5-сценарий, матрица).
- Открытые вопросы (решения в design.md этого change): имя cmdline-флага,
 семантика override-правила, значение `rd.timeout`, какие записи получают
  `degraded` в rootflags.