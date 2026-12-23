# Tasks

> Источник: задача 7.2 change `kernel-update-automation` (перенесена 2026-12-23).
> Правила AGENTS.md: check-first → доклад → разрешение → apply → пост-валидность → журнал.
> Предусловие: `kernel-update-rollout-ai` зелёный (канарейка).

## 1. Инспекция (read-only)

- [ ] 1.1 Инспекция spc: /boot (кладбище ~30 ядер — что удаляемо по retention N=2+safety), /usr/src (скрипты-сарай), рукописный `/etc/dracut.conf` (hostonly="yes", install_items iwlwifi/intel-ibt), grub cfg рукописный, ручные sync-скрипты, имена артефактов (buildstamp/LOCALVERSION) — доклад оператору
- [ ] 1.2 Матрица T1–T6/T8 на UEFI-топологии зелёная (матрица #7; перезапустить при изменении баз)

## 2. Решение по dracut-конфигу

- [ ] 2.1 Проектирование absorption рукописного `/etc/dracut.conf` в drop-in `99-home-it.conf` (hostonly, install_items firmware): что переносится в `kernel.dracut` host_vars, что остаётся; diff-план оператору
- [ ] 2.2 Реализация absorption (шаблон `99-home-it.conf.j2` + host_vars/spc) — проверка в полигоне (прогон роли на госте spc-топологии, если топология запечена; иначе — review diff + check-first на хосте)

## 3. Выкатка и миграция

- [ ] 3.1 `--check --diff --limit spc --tags kernel` — diff оператору; разрешение → apply
- [ ] 3.2 Генерируемый grub cfg (main→ESP→safety) вместо рукописного; ESP-синк; grub-script-check
- [ ] 3.3 Ребут — только с явного согласия оператора; fallback ESP→safety; план rescue (livecd, T8)
- [ ] 3.4 Пост-ребутный чек-лист: uname -r, sha256 == /boot == ESP, dmesg, btrfs stats, сервисы/сеть; firmware iwlwifi/intel-ibt на месте (install_items absorption не сломан)

## 4. Уборка (только после успешной миграции)

- [ ] 4.1 Retention-чистка /boot (~30 ядер → N=2+safety) и /usr/src (скрипты-сарай, v1-скрипты)
- [ ] 4.2 Унификация имён артефактов (buildstamp, `LOCALVERSION=""`) — переименование/пересборка по retention-скрипту
- [ ] 4.3 Удаление ручных sync-скриптов
- [ ] 4.4 Журнал прогона в `doc/kernel-history/`

## Проверка

Матрица T1–T6/T8 зелёная (предусловие); пост-ребутный чек-лист зелёный; журнал закоммичен; рукописный dracut.conf поглощён (или осознанно задокументировано исключение); firmware-зависимости живы.