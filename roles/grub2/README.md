# Роль `grub2`

> openspec change `kernel-update-automation`: генерируемая цепочка записей
> загрузки (задача 4.1; design D1/D7). Текущее состояние хостов: v1-поток
> (шаблон `/etc/default/grub` + handler `grub-mkconfig`). Вкатка генерируемого
> cfg — фаза 7 (канареечный порядок D10: ai → spc → gate).

## Генерируемая цепочка записей (задача 4.1)

Шаблон: `templates/boot/grub/grub.cfg.j2` → `grub.cfg`.
**Ручное писание grub.cfg запрещено** (spec system/boot-layout). Рендер:
скилл `kernel-update` (шаг workflow [5], после сборки — имена артефактов
известны) либо роль (фаза 7). Валидация каждого рендера: `grub-script-check`.

Цепочка записей (design D1):

| # | запись | источник |
|---|---|---|
| 0 | main | kernel+initramfs из `/boot` на btrfs-пуле (`search --fs-uuid`) |
| 1 | esp-fb | копии на той же ESP (переход GRUB на следующую запись при file not found — штатный механизм деградации, D1) |
| 2 | safety | предыдущее ядро+initramfs (btrfs — retention хранит его в /boot; либо ESP — `safety_on_esp`) |
| 3+ | спец-варианты | per-host `kernel.cfg_extra_entries` (ai: `module_blacklist=gpu_unlock`) |

### recordfail-хендшейк (design D7)

- каждая menuentry перед загрузкой ставит `recordfail=1` + `save_env
  recordfail` (grubenv на ESP — хранилище состояния);
- на старте cfg: флаг есть ⇒ предыдущая загрузка не завершилась ⇒
  `default = chain.safety_index` (safety-запись);
- **очистка после успешной загрузки — на стороне ОС**: сервис
  `grub-recordfail-clear` (фаза 7; `grub-editenv` из sys-boot/grub правит
  grubenv на ESP). Без очистки каждая перезагрузка стартовала бы с safety.
  Контракт очистки — часть вкатки (фаза 7), не шаблона.

### Переменные

`grub2.chain` (host_vars/<host>/grub2.yaml; defaults — роль):

| ключ | смысл |
|---|---|
| `enabled` | гейт вкатки генерируемого cfg (фаза 7; сейчас no у всех) |
| `pool_uuid` | fs uuid btrfs-пула (main/safety/спец-записи + `root=UUID=`) |
| `root_subvol` | `rootflags=subvol=` |
| `boot_prefix` | префикс пути к ядру внутри пула — **итог T7** (задача 5.7), отдельная правка; синтаксис device-spec: переменная только `($root)` (голый `(root)` GRUB парсит как net-устройство — «no server is specified», урок полигона 22.12) |
| `esp_uuid` | fs uuid ESP (запись esp-fb) |
| `esp_copies_dir` | каталог на ESP с копиями kernel+initramfs |
| `safety_index` | индекс default-записи при recordfail |
| `safety_on_esp` | источник safety-копий: ESP (true) / btrfs (false) |
| `serial_console` | GRUB_TERMINAL c serial — **только qemu-рендер** (D9) |

Render-time переменные (передаёт скилл/роль при рендере): `kernel_file`,
`initramfs_file`, `safety_kernel_file`, `safety_initramfs_file` — имена
buildstamp-артефактов сборки (D7: `vmlinuz-<kver>-<stamp>` и т.д.).

Существующие `grub2.*` (menu.timeout, menu.default, kernel.options,
distributor) используются шаблоном как есть; ветку прошивки и опции
командной строки НЕ дублируем (задача 2.2: grub-opts живут в
`grub2.kernel.options`).

### Проверка (задача 4.1)

Рендер на тестовых переменных для ai/spc/gate (delegate-рендер в /tmp —
без мутаций хостов) + `grub-script-check` на каждом результате, включая
qemu-вариант с `serial_console: true`. Боевые значения
(pool_uuid/esp_uuid/boot_prefix) — фаза 7 (у ai pool_uuid/root_subvol уже
заполнены из AI/ai/kernel.md §4/§7).

## ESP-синхронизация (задача 4.2)

Скрипт `files/esp-sync.sh` → `/usr/local/sbin/esp-sync.sh` (деплой ролью).
Вызов: скилл `kernel-update` (шаг workflow [5], после сборки) либо вручную
в фазе 7. Синхронизирует копии kernel+initramfs из `/boot` (единственный
источник правды) на загрузочные флешки:

- цели — **только by-id** (пути sdX отвергаются, D8); by-id диска целиком
  резолвится в единственный раздел, `-partN` — как есть;
- монтирование по очереди в tmpdir (trap: umount при любом выходе);
- `rsync -a` копий `--file` в `--copies-dir` на флешке;
- **sha256-сверка** копия == источник на каждой флешке (расхождение =
  провал, пайплайн остановлен — spec: «расхождение = стоп пайплайна»);
- **`diff -r` ESP#1↔ESP#2** — идентичность копий (spec system/boot-layout);
- `--prune` — ротация: удаление копий, отсутствующих в списке `--file`
  (кроме `--protect`). **Контракт:** вызывается только после пост-ребутной
  валидности (workflow [8]); в прогоне обновления safety-копии на ESP не
  перезаписываются и не удаляются (rsync трогает только перечисленные
  имена) — spec: «safety-копии MUST быть недоступны для перезаписи
  процессом обновления до успешной валидности»;
- `--dry-run` — план без мутаций и без монтирования.

Проверка (задача 4.2): shellcheck чист; dry-run на spc с реальными by-id
целями Kingston — корректный план (whole-disk → раздел sdg1/sdh1; `-part1`
— как есть; sdX отвергнут; ничего не смонтировано). Прогон на qemu-госте —
интеграция с задачей 5.x. Реальная синхронизация флешек на живом хосте —
фаза 7 (check-first + разрешение оператора).

## Retention/чистка (задача 4.3)

Реализована скриптом `roles/kernel/files/kernel-retention.sh` (задача 3.4,
политика N=2+safety, защита current/safety) + bash-тест
`tools/test-kernel-retention.sh` — 4 сценария зелёные. Реальный прогон
чистки на spc (кладбище ~30 ядер) — фаза 7.2 после подтверждения оператора
(так задано самой задачей).