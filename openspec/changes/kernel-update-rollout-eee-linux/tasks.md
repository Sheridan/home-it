# Tasks

> Источник: задача 7.4 change `kernel-update-automation` (перенесена 2026-12-23).
> **Триггер: хост online.** Правила AGENTS.md: check-first → доклад оператору →
> явное разрешение → apply → пост-валидность → журнал. Точечный `--limit eee-linux`.
> Предусловие: канареечные rollout'ы (ai, далее spc/gate) зелёные.

## 1. Инспекция топологии (read-only, когда хост online)

- [ ] 1.1 Поднять доступ к eee-linux (ssh);read-only инспекция: /boot (размер, ядра,
      .bak-копии), разметка пула (число/серийники дисков), ESP (размер, серийники,
      формат — GPT/MBR, UEFI/BIOS), grub-схема (рукописный cfg или генерируемый),
      genkernel/dracut, out-of-tree модули, hardware.video — доклад оператору
- [ ] 1.2 Занести топологию в `host_vars/eee-linux` (серийники ESP, boot_path по
      итогу T7, kernel-переменные по схеме из `roles/kernel/defaults/`);
      `ansible-inventory --host eee-linux` без коллизий

## 2. Выкатка и миграция

- [ ] 2.1 `ansible-playbook deploy-eee-linux.yaml --limit eee-linux --tags kernel --check --diff`
      (плейбук создать по образцу deploy-ai.yaml, если его нет) — полный diff оператору
- [ ] 2.2 Явное разрешение оператора → apply (скрипты `/usr/local/sbin`,
      dracut.conf.d drop-in, `70-btrfs-recheck.rules`, expectation out-of-tree)
- [ ] 2.3 Повторный `--check` — идемпотентность (changed=0); DEPRECATION WARNING →
      DEPRECATION.md по правилам
- [ ] 2.4 Генерируемый grub cfg (цепочка main→ESP→safety; схема — по итогам
      инспекции 1.1: UEFI/BIOS, ESP/MBR) вместо рукописного; ESP-синк копий;
      `grub-script-check`
- [ ] 2.5 Ребут — только с явного согласия оператора; fallback ESP→safety;
      план rescue (livecd, T8)
- [ ] 2.6 Пост-ребутный чек-лист: `uname -r`, sha256 работающего ядра == /boot == ESP,
      dmesg без новых error/fail, btrfs device stats, сервисы/сеть живы

## 3. Уборка и журнал

- [ ] 3.1 Retention-чистка старых ядер/.bak-копий (политика N=2+safety; только
      после успешной миграции)
- [ ] 3.2 Журнал прогона в `doc/kernel-history/` (TEMPLATE.md): инспекция, diff,
      apply, гейты, чек-лист, находки

## Проверка

Топология зафиксирована в host_vars; пост-ребутный чек-лист зелёный;
sha256 работающего ядра == /boot == ESP; правило Wall-1 в initrd;
идемпотентность `--check` (changed=0); журнал закоммичен.