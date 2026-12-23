# Роль `kernel` — v2 (в разработке)

> openspec change: `kernel-update-automation` (specs: system/kernel-config,
> system/boot-layout, system/kernel-update). Текущее состояние хостов: v1-скрипты
> (`/usr/src/build.sh`, `/usr/src/configure.sh` — nconfig + genkernel +
> grub-mkconfig), замена — задачи 3.1–3.6; выкатка на хосты — фаза 7 (каждая:
> check-first → разрешение оператора → apply).

## Схема per-host kernel-переменных (задача 2.1)

Все переменные — в top-level дереве `kernel:` в `host_vars/<host>/main.yaml`.

**Ловушки слияния (почему схема не в defaults):**

- ansible **не** делает deep-merge переменных с одним именем из разных источников:
  `kernel:` из host_vars полностью заменяет `kernel:` из defaults роли
  (проверено экспериментом 2026-12-22). Поэтому defaults роли НЕ держат дерево
  `kernel:` — схема документируется здесь, код роли использует `| default(...)`.
- Файлы внутри одного host_vars-каталога тоже сливаются replace-ом (алфавитный
  порядок: позже — побеждает). Дерево `kernel:` у хоста ровно одно — в `main.yaml`;
  отдельный `kernel.yaml` заводить нельзя (замолчит `kernel:` из main.yaml).
  Это же согласуется со стражем `tests/modules/test_vars_layout.py` (раскладка
  «о ключ — один файл-владелец»).

### Структура

```yaml
kernel:
  # legacy v1 (roles/kernel/templates/usr/src/build.sh.j2):
  # удалить после выкатки роли v2 (фаза 7).
  genkernel:
    enabled: yes|no
    options: [...]            # каждое → genkernel --<option>

  # Загрузочные флешки (design D8; задачи 1.4/2.2). Резолв только по
  # серийнику/by-id; буквы sdX и порядок подключения запрещены
  # (spec system/boot-layout). size — объём флешки (partition под ESP//boot).
  boot_flashes:
  - serial: <lsblk SERIAL>
    by_id: /dev/disk/by-id/usb-...   # стабильный путь (серийник закодирован)
    size: <lsblk SIZE>

  # Out-of-tree модули (design D4; задачи 2.1/3.6). Всегда модули (никогда =y);
  # пересборка под новое ядро — шаг workflow [5] через mcp-gentoo
  # (MCP-first, AGENTS.md правило 1); роль только фиксирует expectation.
  # USE фиксируется в репозитории (spec system/kernel-config), формат — как в
  # манифестах пакетов (use.enabled/use.disabled).
  out_of_tree:
  - atom: <category/package>
    use:
      enabled: [...]
      disabled: [...]

  # Спец-записи загрузки (design D1: записи grub 3..N). Тот же kernel+initramfs,
  # что у основной записи, плюс доп. cmdline. Генерируемый шаблон — задача 4.1;
  # ручное писание grub.cfg запрещено (spec system/boot-layout).
  cfg_extra_entries:
  - title: <имя записи в меню>
    options: [...]            # доп. параметры командной строки ядра

  # Критичные built-in символы (задача 3.5; design D4) — полный per-host
  # список из hw-аудита (lspci/lscpu): базовый набор D4 — BTRFS_FS,
  # SATA_AHCI/NVME_CORE (по железу), NIC хоста, USB_XHCI_HCD/USB_XHCI_PCI.
  critical_symbols: [BTRFS_FS, SATA_AHCI, ...]

  # In-tree символы, которые не должны быть =y (in-tree аналоги out-of-tree
  # модулей; сейчас пусто у всех хостов — у nvidia-drivers/gpu_unlock
  # in-tree аналогов нет, nouveau покрыт политикой видео).
  forbid_y: []

  # dracut-конфигурация (design D5; задача 3.3) — шаблон
  # /etc/dracut.conf.d/99-home-it.conf; drop-in с префиксом 99-* dracut
  # читает последним, поэтому перекрывает /etc/dracut.conf и
  # /usr/lib/dracut/dracut.conf.d/*.conf (порядок: dropindirs_sort по
  # basename, см. /usr/sbin/dracut).
  dracut:
    hostonly: "no"|"yes"        # D5: стартовый full-режим («no») для всех хостов
    add_drivers: [...]          # btrfs везде
    force_drivers: [...]        # gpu_unlock — ai
    early_microcode: "yes"|"no"
    microcode_image_dir: /boot  # -> опция dracut early_microcode_image_dir
```

### Значения по хостам (снято read-only 2026-12-22)

| хост | прошивка (`grub2.video.uefi`) | `boot_flashes` | `out_of_tree` | `cfg_extra_entries` |
|---|---|---|---|---|
| ai | UEFI | 2×7.5G General USB Flash Disk | nvidia-drivers (`-X -tools persistenced`), gpu-unlock (`firmware`) | `module_blacklist=gpu_unlock` |
| spc | UEFI | 2×57.7G Kingston DataTraveler 3.0 | nvidia-drivers (`kernel-open`) | — |
| gate | BIOS | JetFlash 1.9G (ext2 /boot) + Transcend 3.7G (shadow, назначение уточнить — фаза 7.3) | — | — |
| eee-linux | ? (offline) | TODO (задача 7.4) | TODO | — |

Ветку прошивки (UEFI/BIOS) в kernel-переменных НЕ дублируем — она уже живёт в
`grub2.video.uefi` (host_vars/<host>/grub2.yaml).

**Расхождение USE (разрешить в фазе 7, задача 7.1):** на ai nvidia-drivers
зафиксированы `-X -tools persistenced` (урок инцидента 19.12: `tools` тянет
gtk+/X-стек); на spc — только `kernel-open` (ветка 595+ — Open Kernel Module/GSP),
без `-X -tools`. При канареечной выкатке унифицировать с согласованием оператора.
USE на хостах (`/etc/portage/package.use/*`) репозиторием пока НЕ управляются —
записи в host_vars от 2026-12-22 являются отправной точкой фиксирования в repo
(spec system/kernel-config: «USE-флаги SHALL быть зафиксированы в репозитории»).

## Конфиг ядра: `defconfig/<host>.config` (задача 3.1, design D3)

- Хранение: `roles/kernel/defconfig/<host>.config` — полный нормализованный
  `.config` на хост (имя файла = `inventory_hostname`). Вариант «base+фрагменты»
  отклонён (D3): при политике «почти всё =y» полный файл проще верифицировать
  (`scripts/config --state`), а диффы читаемы после нормализации.
- Нормализация: сортировка символов по Kconfig, исключение volatile-символов
  (CONFIG_BUILD_SALT и подобные, меняющиеся при каждой сборке). Идемпотентность
  (два прогона → идентичный вывод) — проверка задачи 3.1.
- Bootstrap нового хоста/мажора: `make localyesconfig` с живой системы + чистка
  (LOCALVERSION="", debug-опции off, CC_OPTIMIZE_FOR_PERFORMANCE=y) + hw-аудит
  (lspci/lscpu/активные драйверы → чек-лист =y) → коммит в git (задача 3.2).
- Развёртывание: роль кладёт конфиг, `make olddefconfig` добивает символы новой
  версии ядра. **Git — источник правды**; хост→git только через предложение
  (коммит LLM/оператора), автосинка запрещена (spec system/kernel-config).
- Initial-конфиги (сняты read-only 2026-12-22, нормализованы
  `tools/normalize-kernel-config.py`; идемпотентность проверена):
  - `ai.config` — `/boot/config-6.18.68-gentoo` (md5 == `/usr/src/linux/.config`,
    дерево 6.18.68-gentoo == running);
  - `spc.config` — `/usr/src/linux/.config` (дерево 6.18.52-gentoo.Sheridan.home.spc
    == running; `/boot/config-*` для running-версии на spc отсутствует — кладбище
    старых 6.1.x);
  - `gate.config` — `/boot/config-6.12.16-gentoo.Sheridan.home.gate` (running).
  Нормализация: исключён `CONFIG_BUILD_SALT`, убраны пустые строки; порядок
  Kconfig сохранён. `LOCALVERSION` в initial-снапшотах НЕ тронут (spc/gate — с
  хост-суффиксами): унификация в `""` (design D7) — отдельная правка фазы 7
  (задача 7.2), а не искажение исходного состояния.

## `hardware.video` → политика NOUVEAU (design D4; проверка — задача 3.5)

`hardware.video` — список в `host_vars/<host>/hardware.yaml`; конвенция
`"nvidia" in (hardware.video | default([]))` (та же, что у roles/video):

| `hardware.video` | CONFIG_DRM_NOUVEAU | почему |
|---|---|---|
| содержит `nvidia` | MUST `=n` | built-in nouveau нельзя забленить — только пересборка ядра (грабля инцидента 2026-12-19) |
| содержит `nouveau` | `=m` (только модуль) | built-in конфликтует с out-of-tree nvidia-drivers |
| ключа нет/пусто | политика не применяется | напр. eee-linux |

Текущее состояние: ai — `[nvidia]`, spc — `[nvidia]`, gate — `[nouveau]`,
eee-linux — ключа нет (TODO до инспекции 7.4).

## Критичный built-in чек-лист (design D4; задача 3.5)

Скрипт `roles/kernel/files/kernel-check-builtins.sh` (деплой в
`/usr/local/sbin`) проверяет через `scripts/config --state` три группы:

1. **Критичные символы `=y`** — список per-host в `kernel.critical_symbols`
   (из hw-аудита; все значения сверены с defconfig-снапшотами 2026-12-22):

   | хост | список |
   |---|---|
   | ai | BTRFS_FS, SATA_AHCI, NVME_CORE, R8169 (RTL8125), E1000E (I219-V), USB_XHCI_HCD, USB_XHCI_PCI |
   | spc | BTRFS_FS, SATA_AHCI, NVME_CORE, R8169 (RTL8125), IWLWIFI (AX210, WiFi активен), USB_XHCI_HCD, USB_XHCI_PCI |
   | gate | BTRFS_FS, SATA_AHCI, R8169 (3×RTL8111/8168/8211 — роутер), USB_XHCI_HCD, USB_XHCI_PCI (**без NVMe** — SATA-only машина) |
   | eee-linux | TODO (7.4) — список пуст: задача роли пропускается |

2. **Политика NOUVEAU** по `hardware.video`:
   - `nvidia`: `CONFIG_DRM_NOUVEAU=y` ЗАПРЕЩЁН (built-in нельзя забленить
     без пересборки — грабля инцидента 2026-12-19); spec допускает `=n` или
     `=m` (D4 рекомендует `=n`; `=m` — warning);
   - `nouveau`: `=y` запрещён; `=m` разрешён; символ отсутствует — PASS с
     warning (headless-хост с выключенной DRM-подсистемой, напр. gate:
     `# CONFIG_DRM is not set`, nouveau в рантайме не загружен — проверка
     2026-12-22). Толкование задокументировано: spec запрещает built-in,
     отсутствие built-in не нарушает;
   - `none`: политика не применяется.

3. **`forbid_y`** — in-tree символы, которые не должны быть `=y` (in-tree
   аналоги out-of-tree модулей, spec: «всегда модули»). Сейчас пусто у всех
   хостов: у nvidia-drivers/gpu_unlock in-tree аналогов нет; nouveau покрыт
   политикой видео.

Задача роли: после развёртывания defconfig — прогон против
`/usr/src/linux/.config`; rc=1 роняет прогон («развёртывание неуспешно,
сборка ядра не запускается» — spec system/kernel-config). В `--check` mode
command-задача пропускается. Самостоятельная верификация (задача 3.5, без
apply на хост): скрипт против конфигов репозитория `roles/kernel/defconfig/
<host>.config` (read-only; `scripts/config` берётся из дерева на хосте):
на намеренно испорченной копии — падение с внятным отчётом; на ai/spc/gate —
проход.

## dracut (design D5; задача 3.3)

Роль управляет `/etc/dracut.conf.d/99-home-it.conf` (шаблон
`templates/etc/dracut.conf.d/99-home-it.conf.j2`); значение — в `kernel.dracut`
host_vars. Манифест роли (`defaults/main.yaml`) объявляет `sys-kernel/dracut`
— детектор drift; установка на gate — через mcp-gentoo до фазы 7.3
(AGENTS.md правило 1: Ansible пакеты не устанавливает).

| хост | hostonly | add_drivers | force_drivers | early_microcode | источник microcode |
|---|---|---|---|---|---|
| ai | no (full — принят как есть) | btrfs | gpu_unlock | yes | /boot/intel-uc.img (sys-firmware/intel-microcode) |
| spc | no (D5: стартовый full; перекрывает рукописный main-conf) | btrfs | — | yes | /boot/intel-uc.img |
| gate | no | btrfs | — | yes | /boot/amd-uc.img (sys-kernel/linux-firmware; на gate есть) |
| eee-linux | no | btrfs | — | no (TODO 7.4) | ? |

Заметки:

- **CONFIG_MICROCODE=y** проверен во всех трёх defconfig — механизм early microcode (dracut ищет образы `early_microcode_image_name` в
  `early_microcode_image_dir`, default `/boot`) работоспособен.
- **gpu_unlock (ai):** пакет `sys-kernel/gpu-unlock` сам ставит
  `force_drivers+=" gpu_unlock "` (`/usr/lib/dracut/dracut.conf.d/
  gpu-unlock.conf` — без номера, читается после `10-gpu-unlock.conf` с
  omit_drivers). Дубль force_drivers в роли — намеренный: самодостаточность
  конфигурации (role owns the config), эффект идемпотентен.
- **spc:** рукописный `/etc/dracut.conf` (hostonly="yes", install_items
  iwlwifi/intel-ibt firmware) ролью пока НЕ поглощается — drop-in перекрывает
  только свои ключи; поглощение install_items и итоговое решение — фаза 7.2.
- **gate:** genkernel-хуков в kernel-install нет (проверено read-only
  2026-12-22); задачи «genkernel prepare» в роли — страховка целевого
  состояния. Снос genkernel-пакета и /etc/genkernel.conf — фаза 7.3.
- initramfs-размер: контроль только sanity-гейтом [1 МБ, 512 МБ] (D5, Non-Goals:
  оптимизация размера не цель); 141 МБ на ai — легитимны (GSP-прошивки).

## udev-правило 70-btrfs-recheck.rules (фикс Wall-1; 2026-12-23)

Роль разворачивает `/usr/lib/udev/rules.d/70-btrfs-recheck.rules` — обход
взаимодействия `64-btrfs.rules` (btrfs-progs) с systemd: чек
`BTRFS_IOC_DEVICES_READY` на мультидисковом пуле гонится со сканом соседних
дисков, и при неудаче правило пишет `SYSTEMD_READY=0` в udev db и **никогда
его не снимает** (то же правило при выставленном флаге пропускает ре-чек).
Итог: systemd (PID1) считает диск «not ready» и никогда не активирует
`dev-disk-by\x2duuid-*.device` — загрузка виснет вечно на
`A start job is running for ...` (emergency-фолбэка нет —
`JobTimeoutSec=infinity`). Тот же механизм объясняет интермиттирующие
зависания загрузок на qemu-полигоне (≈1 из ~12 ребутов) и «стену 1» T5 (на
degraded-пуле — детерминированно: диска пула физически нет).

Правило на каждом событии btrfs-блочного устройства повторяет чек готовности
и пишет **текущую истину** (`1`/`0`), перекрыв stale-`0`. Re-trigger из
`64-btrfs.rules:15` (или ручной `udevadm trigger`) даёт застрявшему диску
ре-чек и разблокирует device-unit. Для пула из 2 дисков «оба застряли»
невозможен: второй чек всегда видит `num_devices == total_devices` → ready →
ре-триггер.

- **Доставка:** `dracut` автоматически подхватывает `/usr/lib/udev/rules.d`
  (проверено: diag5l) — правило вступает в силу после следующего пересборного
  прогона initrd (`kernel-build.sh`).
- **Верификация (diag5l, 2026-12-23):** правило доставляется в initrd; на
  change-событиях пишет `SYSTEMD_READY=1` для здорового пула; загрузка → ssh
  → пул цел (devid 1+2). Root cause на уровне исходников: kernel
  `fs/btrfs/super.c` (DEVICES_READY), systemd `src/core/device.c`
  (DEVICE_BUSY_NOT_READY), `udev-builtin-btrfs.c`.
- **Что правило НЕ чинит:** действительно неполную ФС (degraded-пул с мёртвым
  диском) — чек честно вернёт 0, загрузка по-прежнему виснет; degraded-случай
  («стена 1» + «стена 2») записан в tasks.md Workflow follow-up как отдельная
  работа.

## Сборка и retention (задача 3.4; design D6 шаг [5], D7)

Скрипты (роли-файлы → деплой в `/usr/local/sbin`):

- **`kernel-build.sh`** — пайплайн сборки v2:
  `olddefconfig → make bzImage modules → modules_install → установка с
  buildstamp-именами (vmlinuz/System.map/config/initramfs-<kver>-<stamp>) →
  dracut → гейты`. Имена: `kver` = полный KERNELRELEASE
  (`include/config/kernel.release`), `buildstamp` = `YYYY_MM_DD-HH_MM_SS`
  (формат spc-процесса; решает коллизии rebuild'ов одной версии — грабля
  инцидента). Гейты: sha256 дерево==/boot; initramfs-размер в [1 МБ, 512 МБ];
  ветка ESP-сверки — после ESP-синка (задача 4.2). Режим `--dry-run` печатает
  план без мутаций. Чего скрипт НЕ делает: `make install`/installkernel
  (триггернул бы kernel-install-плагины 90-loaderentry/uki-copy в обход
  генерируемого grub.cfg), grub-генерацию, ESP-синк, перезагрузку.
- **`kernel-retention.sh`** — retention N=2+safety (D7; spec
  system/boot-layout): keep = 2 последние сборки + safety (последняя сборка
  предыдущего kver) + `--protect`-файлы + legacy running-ядра
  (`uname -r`: kernel-/vmlinuz-/config-/System.map-/initramfs-* без stamp).
  Удаляет: сборки сверх политики, legacy чужих версий (кладбище spc/ai/gate),
  `.bak-*` и `.old` (кладбище ручных копий). `--dry-run` печатает план;
  реальный прогон на живом хосте — только в фазе 7.2 (spc) после подтверждения
  оператора. Bash-тест на фиктивном каталоге: `tools/test-kernel-retention.sh`
  (4 сценария: dry-run, N=2+safety, --protect, --keep 1).
- **`kernel-bootstrap.sh`** — см. выше (задача 3.2).

Вызов retention из build-скрипта — с `--protect` всех четырёх файлов новой
сборки (свежая сборка никогда не удаляется).

Проверка (задача 3.4): shellcheck чист на всех трёх скриптах; retention-тест
зелёный; `kernel-build.sh --dry-run` на spc печатит корректный план
(kver=6.18.52-gentoo.Sheridan.home.spc из kernel.release, buildstamp spc-формата).

## Out-of-tree модули (задача 3.6; design D4)

Пер-host список — `kernel.out_of_tree` (host_vars): atom + USE-флаги
(формат манифеста пакетов). Текущее состояние (снято read-only 2026-12-22,
согласовано с expectation-переменными):

| хост | expectation | установлено на хосте (2026-12-22) |
|---|---|---|
| ai | x11-drivers/nvidia-drivers (`-X -tools persistenced`), sys-kernel/gpu-unlock (`firmware`) | nvidia-drivers-595.112.07-r2, gpu-unlock-2.0.0 ✓ |
| spc | x11-drivers/nvidia-drivers (`kernel-open`) | nvidia-drivers-595.112.07-r2 ✓ |
| gate | — (nouveau — in-tree) | нет out-of-tree пакетов ✓ |
| eee-linux | TODO (7.4) | ? |

Границы (spec system/kernel-config, design D4/D6):

- out-of-tree модули — **всегда модули** (никогда `=y` в конфиге ядра;
  проверка `forbid_y` — задача 3.5);
- пересборка под новое ядро — шаг workflow [5] **через mcp-gentoo**
  (MCP-first, AGENTS.md правило 1), до перезагрузки; роль и build-скрипт
  модули не пересобирают;
- роль **только фиксирует expectation**: деплоит
  `/usr/local/share/kernel-update/expected-modules.yaml` (шаблон из
  host_vars) — вход для гейтов скилла, выполняемых на хосте;
- гейт скилла (задача 6.1): для каждого atom — модуль(и) присутствуют под
  новое ядро в `/lib/modules/<kver>/` до запроса согласия на перезагрузку;
- USE-флаги фиксируются в репозитории (host_vars); `/etc/portage/package.use`
  на хостах пока не управляется репозиторием — записи host_vars от
  2026-12-22 отправная точка (см. также расхождение USE ai/spc выше).

## Параметры загрузочной схемы (задача 2.2)

```yaml
  boot_path: /boot   # целевой путь в единой схеме (design D1): /boot на btrfs-пуле
```

- Расхождения текущего состояния (gate: /boot ext2 на USB-флешке; spc: live-ядро
  на ESP, btrfs-копия протухла) устраняются в фазах 7.2/7.3.
- Итог T7 (2026-12-23, design Апендикс A): победитель — схема (a) верхнеуровневый
  подтом `boot` (GRUB всегда видит /boot с FS-tree, без скрытых состояний); (b)
  `/root/boot` — подтверждённый рабочий запасной (текущая схема базы/прода, нулевая
  миграция); (c) set-default 256 — fail (GRUB игнорирует default-subvol). Миграция
  на (a) — фаза 7 по хостам.
- Опции командной строки ядра НЕ дублируем — живут в `grub2.kernel.options`
  (roles/grub2, host_vars/<host>/grub2.yaml).