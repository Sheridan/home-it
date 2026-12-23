# Tasks

> Источник: задача 7.1 change `kernel-update-automation` (перенесена 2026-12-23).
> Правила AGENTS.md: check-first → доклад оператору → явное разрешение → apply →
> пост-валидность → журнал. Точечный деплой (`--limit ai`), полные прогоны группы запрещены.

## 1. Предполётная инспекция (read-only)

- [ ] 1.1 Инспекция ai (read-only): состояние /boot (ядра, .bak-копии), grub cfg (рукописный — что именно делает), /usr/src (старьё), /etc/dracut.conf(.d), серийники дисков vs host_vars — доклад оператору
- [ ] 1.2 Сверка предусловий: матрица зелёная минус T5 (матрица #7 — при изменении баз с 2026-12-23 перезапустить `matrix.sh`), итог T7 применён (`host_vars/ai` boot_path), Wall-1 правило в роли (`70-btrfs-recheck.rules`, commit `797a09b`)

## 2. Выкатка роли kernel v2

- [ ] 2.1 `ansible-playbook deploy-ai.yaml --limit ai --tags kernel --check --diff` — полный diff оператору
- [ ] 2.2 Явное разрешение оператора → apply (скрипты `/usr/local/sbin`, `/etc/dracut.conf.d/99-home-it.conf`, `/usr/lib/udev/rules.d/70-btrfs-recheck.rules`, expectation out-of-tree)
- [ ] 2.3 Повторный `--check` — идемпотентность (changed=0); DEPRECATION WARNING → DEPRECATION.md по правилам

## 3. Миграция на генерируемую загрузочную схему

- [ ] 3.1 Генерируемый grub cfg (цепочка main→ESP→safety, итог T7 — схема (a) верхнеуровневый boot-подтом) вместо рукописного; ESP-синк копий; `grub-script-check`
- [ ] 3.2 Ребут на генерируемую цепочку — только с явного согласия оператора; при неудаче — fallback ESP→safety, план rescue (livecd, T8)
- [ ] 3.3 Пост-ребутный чек-лист: `uname -r`, sha256 работающего ядра == /boot == ESP, dmesg без новых error/fail, btrfs device stats, сервисы/сеть живы

## 4. Уборка и журнал

- [ ] 4.1 Retention-чистка `.bak`-копий и рукописных sync-скриптов (политика N=2+safety; только после успешной миграции)
- [ ] 4.2 Журнал прогона в `doc/kernel-history/` (TEMPLATE.md): инспекция, diff, apply, гейты, чек-лист, находки

## 5. Отдельный следующий прогон (не блокер этого change)

- [ ] 5.1 Полное обновление ядра по скиллу `kernel-update` на ai (sources через mcp-gentoo → тюнинг → сборка → гейты → разрешение → ребут → чек-лист → журнал) — после успешной миграции

## Проверка

Пост-ребутный чек-лист зелёный; журнал в `doc/kernel-history/` закоммичен; sha256 работающего ядра == /boot == ESP; правило Wall-1 в initrd ai (после dracut-прогона); идемпотентность `--check` (changed=0).