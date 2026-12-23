# Proposal

> Источник: задачи 7.3 и 5.3 (BIOS-ветка полигона) change `kernel-update-automation`
> (перенесены 2026-12-23 — разбивка change по количеству хостов, решение оператора).

## Why

**gate — самый рискованный хост переноса**: BIOS-ветка (SeaBIOS, MBR-схема), /boot на ext2 (не btrfs), genkernel вместо dracut, ESP 1.9G под вопросом по месту. Repo-side готовность UEFI-ветки не покрывает gate: BIOS-топология полигона не запечена и не прогнана (задача 5.3, BIOS-ветка). Сначала — полигонная BIOS-ветка (доказуемость), потом — миграция хоста «оператором у монитора».

## What Changes

- **Полигон, BIOS-ветка ( прежнее 5.3):** `bake.sh` для gate-топологии (SeaBIOS): разметка MBR-схема, grub в MBR, базы + manifest; матрица T1–T6, T8 на BIOS-топологии зелёная; placement core.img по итогам qemu-BIOS-эмуляции.
- **Хост gate:** миграция /boot ext2 → btrfs; genkernel → dracut; генерируемый grub cfg (BIOS-схема: без ESP-цепочки? — по итогам инспекции и полигона); placement core.img; замер места на ESP 1.9G под копии+retention ДО apply (при нехватке — замена флешки / retention N=1).
- Ребут — только с явного согласия оператора, **оператор у монитора** (BIOS-ветка — худший кейс rescue-пути).
- BREAKING: нет — retention + MBR-старая запись как откат, livecd-путь (T8).

## Capabilities

- Не создаются: перенос уже специфицированного поведения (системные дельты синкаются при архивации `kernel-update-automation`).
- Дельта `tests/qemu-testbed` (сценарий «Эмуляция BIOS-хоста (gate-ветка)») уже содержится в спеке `kernel-update-automation` — этот change её **доводит до выполненного состояния** (bake+матрица BIOS-ветки) — task-работа, не новый контракт. Change объявляет `skip_specs: true`.

## Impact

- Хост **gate**: миграция /boot (ext2→btrfs), genkernel→dracut, ребут — максимальный риск ветки; оператор у монитора; замер ESP до apply.
- Репозиторий: базы полигона `.qemu/bases/gate/`, `host_vars/gate`, журнал.
- Координация: после `kernel-update-rollout-ai` (и желательно spc) — канареечный порядок; BIOS-ветка полигона — первый шаг этого change.