# Proposal

> Источник: задача 7.2 change `kernel-update-automation` (перенесена 2026-12-23 —
> разбивка change по количеству хостов, решение оператора).

## Why

После успешной канареечной миграции ai (change `kernel-update-rollout-ai`) — перенос **spc**: на хосте накопилось /boot-кладбище (~30 ядер), скрипты-сарай в /usr/src, рукописный grub и sync-скрипты, имена артефактов без buildstamp. Целевая схема (роль v2 + генерируемая цепочка + retention) уже верифицирована в полигоне; spc — следующий по канареечному порядку.

## What Changes

- Чистка /boot и /usr/src по retention-политике (N=2+safety), унификация имён артефактов (buildstamp, `LOCALVERSION=""`).
- **Решение по рукописному `/etc/dracut.conf` spc** (hostonly="yes", `install_items` iwlwifi/intel-ibt firmware): поглощение в drop-in роли `99-home-it.conf` (role owns the config) — сейчас drop-in перекрывает только свои ключи; финальное решение и реализация — в этом change.
- Миграция grub на генерируемую цепочку; удаление ручных sync-скриптов.
- Ребут — только с явного согласия оператора; пост-чек-лист; журнал.
- BREAKING: нет — retention сохраняет откат, fallback-цепочка ESP→safety, livecd-путь (T8).

## Capabilities

Не создаются и не модифицируются — операционный перенос уже специфицированного поведения (дельты `kernel-update-automation` синкаются при его архивации). Change объявляет `skip_specs: true`.

## Impact

- Хост **spc**: ребут; удаление ~30 старых ядер и сараев (только после успешной миграции; retention N=2+safety как страховка).
- Репозиторий: `host_vars/spc` (dracut-ключи: hostonly, install_items — absorption), журнал.
- Предусловие: матрица T1–T6/T8 зелёная на UEFI-топологии (достигнута — матрица #7; при изменении баз перезапустить).
- Координация: после `kernel-update-rollout-ai` (канарейка должна быть зелёной).