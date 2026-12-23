# Design: kernel-degraded-boot

## Context

Две стены (diag 2026-12-23, см. proposal):

- **Стена-1**: `64-btrfs.rules` (btrfs-progs) sticky-ит `SYSTEMD_READY=0` в udev db,
  когда чек `BTRFS_IOC_DEVICES_READY` не готов. Для здорового пула гонку закрывает
  `70-btrfs-recheck.rules` (commit `797a09b`: ре-чек + запись текущей истины на
  каждом событии). Для degraded-пула чек **правдиво** не готов (диска нет) →
  `SYSTEMD_READY=0` остаётся → systemd device-unit (`DEVICE_BUSY_NOT_READY`) не
  plug'ится → вечный hang, `JobTimeoutSec=infinity`, emergency не происходит.
- **Стена-2**: `rootflags=subvol=root` без `degraded` → degraded btrfs mount
  падает (`BTRFS error: failed to read chunk tree: -2 / open_ctree failed: -2`);
  dracut флаг сам не добавляет. Проверено на хосте (read-only-эксперимент
  2026-12-23): `degraded` в rootflags безвреден для целой ФС (монтируется OK).

Требования: degraded-пул → загрузка ИЛИ чистый отказ (emergency + rdsosreport);
никогда вечный hang; здоровая загрузка и защита от гонки Wall-1 не сломаны.

## Decisions

### D1. Стена-2: `degraded` в rootflags записей GRUB

Генерируемый grub cfg (роль kernel) добавляет `degraded` к `rootflags` записей
загрузки. Безвредность для целого пула проверена эмпирически. Открытый вопрос —
какие записи: все (main/fallback/safety) или только штатные; предпочтение — все, т.к.
безвредность проверена, а Mixed-состояния (safety без флага) лишняя ветка.

### D2. Стена-1: cmdline-флаг + override-правило через `IMPORT{cmdline}`

udev-правило (роль kernel, рядом с `70-btrfs-recheck.rules`) использует
`IMPORT{cmdline}` — импорт переменных kernel cmdline в udev env — и при наличии
флага degraded-режима переопределяет `SYSTEMD_READY` для устройств пула.
Смысл: в degraded-режиме «пул не готов по определению» — это ожидаемое состояние,
device-unit должен plug'иться, чтобы initramfs/smoketest доехали до mount с
`degraded`-флагом.

Открытые вопросы (зафиксировать до реализации):
- имя флага (напр. `btrfs_degraded=1` vs вывод из наличия `degraded` в rootflags —
  второе самодокументируется, но смешивает два сигнала);
- кто выставляет флаг: постоянная cmdline (тогда override always-on — риск
  ослабления Wall-1-защиты здорового пула) или спец-запись GRUB / ручная дописка
  оператором при rescue-загрузке;
- точная семантика override: только для устройств пула (по ID_BTRFS/fs-тип),
  только когда чек правдиво не готов.

**Ограничение-гейт**: любое решение не должно ослаблять фикс Wall-1 здорового пула
(регресс: матрица T1–T4/T6/T8 + многократные ребуты здорового пула в полигоне).

### D3. `rd.timeout=<N>` — safety-net вместо вечного hang

`rd.timeout` (dracut/systemd: JobTimeoutSec для device-джобов) конвертирует
зависание в чистый отказ: «Timed out waiting for device» → emergency shell +
rdsosreport. Значение N — открытый вопрос (замер в полигоне: degraded-скан пула
+ margin; ориентир — заметно больше времени healthy-скана, но ≪ infinity).
Ставится штатно (не только в rescue-режиме): даже при ошибке D2 хост не виснет
вечно, а даёт оператору диагностику.

### D4. Полигон — критерий приёмки

T5 (отвязка диска пула через QMP → загрузка) должен стать зелёным. Регресс:
T1–T4, T6, T8 зелёные; здоровые ребуты (включая гонку Wall-1 — серия ребутов)
не сломаны. Матрица целиком зелёная — предусловие миграций усиливается.

## Open questions (до реализации)

1. Имя и источник cmdline-флага (D2).
2. Семантика override-правила (D2).
3. Значение `rd.timeout` (D3) — замер в полигоне.
4. Какие GRUB-записи получают `degraded` rootflags (D1).
5. Выкатка на хосты: в рамках rollout-changes (после их check-first) или отдельный
   точечный прогон — по согласованию с оператором.

## Risks

- Override-правило ослабит защиту здорового пула от гонки → регресс-гейт: серия
  ребутов здорового пула в матрице + визуальная проверка `SYSTEMD_READY` db.
- `rd.timeout` слишком мал → ложные emergency на медленном healthy-скане → замер
  в полигоне до выбора N.
- `degraded` в rootflags на здоровом пуле — проверен как безвредный, но
  подтверждается регрессом T1 (штатное обновление) в полигоне.