# Tasks

> Источник: задачи 7.3 + 5.3 (BIOS-ветка) change `kernel-update-automation` (перенесены 2026-12-23).
> Правила AGENTS.md: check-first → доклад → разрешение → apply → пост-валидность → журнал.
> **Оператор у монитора на всех ребутах gate.** Порядок: сначала полигонная BIOS-ветка, потом хост.

## 1. Полигон: BIOS-ветка (прежнее 5.3)

- [ ] 1.1 `bake.sh gate`: старт с livecd → SeaBIOS-загрузка → разметка MBR-схема → btrfs raid1 → stage3 → chroot → базовая установка → сборка ядра → dracut → grub в MBR на обе флешки → manifest.yaml (версии, sha256, серийники, subvol) → базы RO
- [ ] 1.2 Проверка bake BIOS: гость грузится с SeaBIOS (serial.log — приглашение shell), sha256 manifest == файлы баз
- [ ] 1.3 Матрица T1–T6, T8 на BIOS-топологии (gate) зелёная — report.json; serial.log-артефакты
- [ ] 1.4 Placement core.img (BIOS-схема) — по итогам qemu-BIOS-эмуляции; зафиксировать решение в design/README роли

## 2. Инспекция gate (read-only)

- [ ] 2.1 Инспекция gate: /boot ext2 (размер, занято, ядра), ESP 1.9G (свободно — замер ДО любых apply), genkernel-артефакты (kernel-install хуки), grub (MBR, рукописный cfg), place core.img — доклад оператору
- [ ] 2.2 сверка с host_vars/gate; уточнения — в host_vars

## 3. Миграция хоста (оператор у монитора)

- [ ] 3.1 Замер места на ESP под копии+retention; при нехватке — решение: замена флешки / retention N=1 (согласование с оператором)
- [ ] 3.2 `--check --diff --limit gate --tags kernel` — diff оператору; разрешение → apply
- [ ] 3.3 Миграция /boot ext2 → btrfs (копия+верификация sha256, старая запись как откат)
- [ ] 3.4 genkernel → dracut (отключение genkernel-хуков kernel-install — задача роли уже есть; dracut-конфиг из роли)
- [ ] 3.5 Генерируемый grub cfg (BIOS-схема по итогам 1.4); grub-script-check
- [ ] 3.6 Ребут — с явного согласия оператора, у монитора; fallback: старая MBR-запись; план rescue: livecd (T8 BIOS-вариант)
- [ ] 3.7 Пост-ребутный чек-лист: uname -r, sha256 == /boot == ESP, dmesg, btrfs stats, сервисы/сеть

## 4. Уборка и журнал

- [ ] 4.1 Retention-чистка старых ядер/.bak (N=2+safety — или N=1 по решению 3.1)
- [ ] 4.2 Журнал прогона в `doc/kernel-history/`: bake BIOS, матрица, инспекция, замер ESP, diff, apply, чек-лист, находки

## Проверка

BIOS-топология в qemu зелёная (T1–T6, T8); замер ESP сделан ДО apply; пост-ребутный чек-лист зелёный; /boot на btrfs; genkernel-хуков нет; журнал закоммичен.