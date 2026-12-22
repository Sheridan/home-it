# Сверочная таблица: наработки инцидента AI/ai → правила и проверки repo

Поглощение (задача 6.3 openspec change `kernel-update-automation`): требования
`kernel.md` §1–§9 и чек-листы history-доков инцидента 2026-12-19/20 (ai)
переехали в repo; каждый пункт маппится на правило/проверку ниже.

Артефакты вне repo (источником правды не считаются, остаются для разбора):

- `/home/sheridan/AI/ai/kernel.md` (§1–§9);
- `/home/sheridan/AI/ai/history/*.md` (хроники установки и инцидента);
- `/home/sheridan/AI/ai/install-gentoo.md` (рецепт установки — qemu-bake, задача 5.3).

## kernel.md §1–§9 → где живёт сейчас

| пункт | требование | где в repo |
|---|---|---|
| §1 | сборка из `gentoo-sources`; конфиг под железо; debug off; производительность; `mitigations=off`; firewall не настраивается | роль kernel: `defconfig/<host>.config` + bootstrap-чистка (`kernel-bootstrap.sh`: LOCALVERSION="", debug off, CC_OPTIMIZE_FOR_PERFORMANCE=y); cmdline — `grub2.kernel.options` (ai: mitigations=off); spec system/kernel-config |
| §2 | 2 загрузочные флешки-копии, серийники, by-id; не путать с livecd | `host_vars kernel.boot_flashes` (serial+by_id+size; ai — перенесено из §2, сверено с lsblk 2026-12-22); spec system/boot-layout «только by-id/серийник»; `esp-sync.sh` отвергает не-by-id цели; livecd-замок — SKILL.md «Правила by-id» + комментарий host_vars ai |
| §3 | схема загрузки: ESP на флешках + GRUB; ядро+initramfs в /boot на btrfs; копии на ESP = fallback; dracut | design D1 (вариант C+); шаблон `roles/grub2/templates/boot/grub/grub.cfg.j2` (цепочка main→esp-fb→safety→спец); роль kernel v2 (dracut-конфиги); spec system/boot-layout |
| §4 | cmdline: `root=UUID=…`, `rootflags=subvol=root`, `rw`, `mitigations=off` | `grub2.chain` (pool_uuid, root_subvol) + macro `cmdline()` в шаблоне; `grub2.kernel.options` |
| §5 | процедура синхронизации ESP: монтирование по очереди по by-id, идентичность, `diff -r`, sha256 | `esp-sync.sh` (полный пайплайн с гейтами + --prune-контракт); spec boot-layout «Синхронизация флешек при обновлении» |
| §6 | GRUB↔btrfs: FS-tree (subvolid=5) vs subvol root; фикс set-default 256; main-путь не проверен | T7 (задача 5.7, qemu): три кандидата D2, победитель — «GRUB reliably видит ядро с FS-tree»; хук результата — `grub2.chain.boot_prefix`; пост-ребутный чек-лист «какая запись сработала» |
| §7 | ключевые UUID: btrfs RAID1 root `51ffbeec-744d-4bab-ba4f-ad25d0b387b6`, subvol root (ID 256) | `host_vars/ai/grub2.yaml: chain.pool_uuid` (заполнен); NVMe-data/swap — fstab хоста (вне области kernel) |
| §8 | состояние ESP целевых флешек; решение «зачистить ESP» (2026-12-19) | history-артефакт; боевые `esp_uuid`/`esp_copies_dir`/`boot_prefix` — фаза 7 (после инспекции ESP-разметки) |
| §9 | аппаратный профиль для конфига: AHCI, xHCI PCH + ASMedia ASM2142/3142 + ASM3242, NVMe, r8169 (RTL8125), e1000e (I219-V), VT-d; Cascade Lake-X | `host_vars/ai/main.yaml: kernel.critical_symbols` (BTRFS_FS, SATA_AHCI, NVME_CORE, R8169, E1000E, USB_XHCI_HCD, USB_XHCI_PCI); проверка — `kernel-check-builtins.sh` (задача 3.5) |

## Пункты инцидента (design.md Context 1–8) → правила/проверки

| # | пункт инцидента | правило/проверка в repo |
|---|---|---|
| 1 | GRUB читает btrfs с FS-tree; /boot внутри subvol root невидим; main-запись молча падала → система грузилась с ESP-fallback с самой установки | T7-эксперимент в qemu (задача 5.7) — выбор схемы GRUB↔subvol; `grub2.chain.boot_prefix` — хук результата; пост-ребутный чек-лист: `uname -r` == ожидаемое + диагностика «какая запись сработала» (SKILL.md [7]); spec boot-layout: цепочка записей и деградация как штатный механизм |
| 2 | «читает ли GRUB multi-device btrfs RAID1 / block-group-tree» — не проверено | T7 на multi-device raid1 (задача 5.7; design Risks); до зелёного T7 миграция живых хостов запрещена (D10) |
| 3 | built-in nouveau (CONFIG_DRM_NOUVEAU=y из localyesconfig) нельзя забленить — только пересборка | `kernel-check-builtins.sh`: nvidia-хост + DRM_NOUVEAU=y = FAIL (группа 2 политики NOUVEAU); задача роли после defconfig-деплоя (rc=1 → сборка не запускается); spec kernel-config «Built-in nouveau на nvidia-хосте»; bootstrap-чистка + hw-аудит (3.2) |
| 4 | ESP-копии ядер — спасательный круг; kernel.md §5 закрепил их как часть процедуры | design D1 (C+): ESP = загрузчик + синхронизируемые копии; `esp-sync.sh` (sha256 tree==/boot==ESP + diff -r ESP#1↔#2); запись 1 цепочки (esp-fb); гейты SKILL.md [5] |
| 5 | буквы USB-флешек и порты плавают — только by-id/серийник | design D8; `host_vars kernel.boot_flashes`; `esp-sync.sh` (_sdX-отказ в коде_); SKILL.md «Правила by-id»; spec boot-layout |
| 6 | nvidia-drivers: USE `-X -tools` явно (IUSE +X +tools по умолчанию; tools тянет gtk+/X-стек); ветка 595+ — Open Kernel Module (GSP) | `host_vars kernel.out_of_tree` USE зафиксирован в repo (ai: -X -tools persistenced; spc: kernel-open) — spec kernel-config «USE-флаги SHALL быть зафиксированы в репозитории»; расхождение USE ai/spc — roles/kernel/README (унификация в 7.1); гейт [5]: модули под новым kver |
| 7 | gpu-unlock: initramfs 54→141 МБ легитимен (GSP-прошивки 84+29 МБ); после FLR ~3 мин «немого» GPU — сервисы с GPU-зондом ждут | design D5 + Non-Goals (размер — только sanity-гейт [1 МБ, 512 МБ]); пост-ребутный чек-лист SKILL.md: пункт «GPU-окно после FLR» (митигации gpu-wait drop-in + nvidia-persistenced применены на ai — роль не мешает); `kernel.out_of_tree`: sys-kernel/gpu-unlock (USE firmware); спец-запись `module_blacklist=gpu_unlock` — `kernel.cfg_extra_entries` + шаблон grub.cfg |
| 8 | rebuild при неизменной версии ядра → коллизии имён, `.bak-*`-кладбище | design D7: buildstamp-имена (`vmlinuz-<kver>-<stamp>`); `kernel-build.sh` (установка с buildstamp); retention N=2+safety (`kernel-retention.sh` + bash-тест `tools/test-kernel-retention.sh`); `.bak-*`/`.old` — под управляемую чистку (4.3/7.2); spec boot-layout «Retention ядер и initramfs с различением сборок одной версии» |

## Чек-листы history-доков → пост-ребутная валидность (SKILL.md [7])

- **boot-fix-grub-btrfs-subvol (19.12, §3 «Проверка после ребута»)**: версия
  ядра; микрокод early (`Updated early from … → Current revision …`); прошивка
  NIC (r8169 `rtl8125a-3.fw` без ошибки -2); btrfs device stats (missing 0,
  нули); swap; chrony; сеть; default subvol — всё в чек-листе SKILL.md
  (default subvol — в части T7-итог/boot_prefix). Наблюдения (ALARM по
  напряжениям nct6797, fan 0 RPM, intrusion, AUXTIN3) — косметика сенсоров,
  вне области ядра.
- **nvidia-proprietary-driver (19.12)**: `nvidia-smi` (версия+CUDA);
  `lspci -k` → `Kernel driver in use: nvidia` (nouveau нет); dmesg NVRM loading
  + GSP-прошивка; тинаж `P` — ожидаемо для out-of-tree; lsmod (nvidia,
  nvidia_uvm, nvidia_drm); сенсоры — в чек-листе SKILL.md (модули/dmesg) и
  hw-аудит (3.2).
- **gpu-unlock-install (20.12)**: `/proc/cmdline` содержит `gpu_unlock.targets`;
  `journalctl -k | grep gpu_unlock` → `gpu_unlock: unlocked`; `nvidia-smi` под
  root и под пользователем; **инцидент strata@qwen4**: «немое» GPU-окно ~3 мин
  после FLR (GSP-прошивка + /dev/nvidia* запоздали; служба стартовала в окне и
  упала) → чек-лист SKILL.md «GPU-окно после FLR» + митигации (gpu-wait
  drop-in ExecStartPre-ожидание `nvidia-smi -L`, nvidia-persistenced); USE
  `firmware` — только host-side package.use (package.use оверлея portage на
  хост НЕ действует) → пометка в roles/kernel/README + SKILL.md [5].
- **firmware-microcode-kernel-sensors (19.12)**: dracut — ПОСЛЕ мержа
  firmware/microcode-пакетов (первый dracut до мержа intel-microcode дал
  initramfs без микрокода) → порядок шага [5] в SKILL.md; `/boot/intel-uc.img`
  — от sys-firmware/intel-microcode, `/boot/amd-uc.img` — от
  sys-kernel/linux-firmware (происхождение установлено 2026-12-22: CONTENTS
  пакетов); механизм early microcode dracut (`early_microcode_image_dir=/boot`)
  — dracut-шаблон роли + README; TSC/clock-skew (firmware-bug ai) → `make clean`
  при аномалиях — SKILL.md «Грабли сборок».

## Прочие поглощённые находки

- **quirks mcp-gentoo** (из firmware-microcode + gpu-unlock): `search_files` по
  content ненадёжен; `inspect_package` показывает дефолтные +USE как disabled —
  авторитетен `pretend`; `pgrep -f "emerge.*"` внутри ssh матчит саму себя;
  pending `._cfg*`-конфиги не мержить вслепую — SKILL.md «Грабли» + «Границы».
- **livecd-замок ai**: Kingston DataTraveler 3.0 `4CEDFB77958BE821795B0008` —
  не целевая флешка, не трогать (kernel.md §2) — SKILL.md «Правила by-id» +
  комментарий в host_vars/ai/main.yaml.
- **ai: нет deploy-плейбука с ролью kernel** (находка задачи 3.3): ai не входит
  в deploy-linux-{servers,workstations} — транспорт выкатки решён:
  `deploy-ai.yaml` (узкий плейбук kernel+grub2, решение оператора
  2026-12-22; см. также SKILL.md [1]).