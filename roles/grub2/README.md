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
| `boot_prefix` | префикс пути к ядру внутри пула — **итог T7** (задача 5.7), отдельная правка |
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