# 2026-12-22 — ai — dry-run процедуры bootstrap конфигурации ядра

## Сводка

| поле | значение |
|---|---|
| Дата | 2026-12-22 |
| Хост | `ai` |
| Тип | dry-run (подготовка repo-фазы; мутаций хоста нет) |
| Основание | openspec change `kernel-update-automation`, задача 3.2 (проверка: «dry-run на ai с записью результата в журнал») |
| Статус | успех (read-only, хост не изменён) |
| Ядро | без изменений (running: 6.18.68-gentoo) |

## Инструменты

- ansible ad-hoc `script` модуль: `roles/kernel/files/kernel-bootstrap.sh --dry-run
  --tree /usr/src/linux --critical-symbols "R8169 E1000E"` (read-only по построению:
  в dry-run не запускаются localyesconfig/olddefconfig; выполняются только
  read-only команды — scripts/config --state, lscpu, lspci -k, lsmod, uname).
- Проверка локально на spc (свой tree `/usr/src/linux` → 6.18.52-gentoo):
  dry-run тоже отработал, shellcheck чист.

## Шаги

1. Написан `roles/kernel/files/kernel-bootstrap.sh` (задача 3.2): localyesconfig
   с живой системы + чистка (LOCALVERSION="", DEBUG_INFO/DEBUG_KERNEL off,
   CC_OPTIMIZE_FOR_PERFORMANCE=y) + hw-аудит + отчёт символов; режимы
   --dry-run/--tree/--config-out/--critical-symbols.
2. shellcheck 0.11.0 — без замечаний.
3. Локальный dry-run на spc — отчёт корректен.
4. Dry-run на ai через ansible script — отчёт корректен, rc=0.

## Результаты dry-run на ai

**Состояние символов чистки (текущий .config дерева 6.18.68-gentoo):**

| символ | текущее | целевое (чистка D3) |
|---|---|---|
| CONFIG_LOCALVERSION | `` (пусто) | `` — уже соответствует (единый стиль D7) |
| CONFIG_LOCALVERSION_AUTO | n | — |
| CONFIG_DEBUG_INFO | **y** | **n** — обнаружен дрейф от требования kernel.md §1 («debug-опции отключены»); чистка bootstrap выключит |
| CONFIG_DEBUG_KERNEL | **y** | **n** — то же |
| CONFIG_CC_OPTIMIZE_FOR_PERFORMANCE | y | y — уже соответствует |

**Базовый критичный чек-лист (все =y — хорошо):** BTRFS_FS=y, SATA_AHCI=y,
NVME_CORE=y, USB_XHCI_HCD=y, USB_XHCI_PCI=y.

**hw-аудит (сверено с AI/ai/kernel.md §9 — совпадает):**

- CPU: Intel Core i9-10900X (10C/20T, Cascade Lake-X) — GenuineIntel;
- NIC: `e1000e` (Intel I219-V, 00:1f.6) + `r8169` (Realtek RTL8125 2.5GbE, 05:00.0)
  → для чек-листа задачи 3.5: CONFIG_E1000E=y, CONFIG_R8169=y;
- USB: xHCI PCH (00:14.0) + ASMedia ASM2142/ASM3142 (02:00.0) + ASM3242 (06:00.0),
  драйвер xhci_hcd/xhci_pci;
- SATA: AHCI (00:17.0, драйвер ahci); NVMe: Kingston KC3000 (07:00.0, драйвер nvme);
- активные модули: `gpu_unlock nvidia nvidia_drm nvidia_modeset nvidia_uvm`
  — подтверждает out-of-tree expectation из host_vars (задача 3.6):
  nvidia-drivers + gpu-unlock.

**Вывод для future-прогона bootstrap на ai:** реальный прогон (`--dry-run` убрав)
выполнит чистку DEBUG_INFO/DEBUG_KERNEL → n + olddefconfig; остальной конфиг уже
близок к целевому. Результат затем нормализуется
(`tools/normalize-kernel-config.py`) и коммитится в `roles/kernel/defconfig/ai.config`
(initial-снапшот уже закоммичен в задаче 3.1 — реальный bootstrap будет отдельной
правкой при смене версии ядра).

## Гейты валидности

n/a — dry-run, сборка/установка не выполнялись.

## Пост-ребутный чек-лист

n/a — перезагрузка не выполнялась и не планировалась.

## Откат

Не потребовался: прогон read-only, состояние хоста не изменено.

## Вывод

Процедура bootstrap (скрипт + режим dry-run) работоспособна; hw-данные ai
сверены с kernel.md §9. Пилный прогон bootstrap на qemu-госте — при готовности
полигона (задача 5.3, интеграция).

## Приложение: лог прогона (ai)

```text
[bootstrap] дерево: /usr/src/linux (readlink: /usr/src/linux-6.18.68-gentoo)
[bootstrap] РЕЖИМ DRY-RUN: никаких мутаций (localyesconfig/olddefconfig не запускаются)
[bootstrap] --- Состояние символов чистки (ожидаемо: LOCALVERSION='', debug off, PERF=y):
[bootstrap]   CONFIG_LOCALVERSION =
[bootstrap]   CONFIG_LOCALVERSION_AUTO = n
[bootstrap]   CONFIG_DEBUG_INFO = y
[bootstrap]   CONFIG_DEBUG_KERNEL = y
[bootstrap]   CONFIG_CC_OPTIMIZE_FOR_PERFORMANCE = y
[bootstrap]   CONFIG_CC_OPTIMIZE_FOR_SIZE = n
[bootstrap] --- Базовый критичный чек-лист (=y обязателен, design D4):
[bootstrap]   CONFIG_BTRFS_FS = y
[bootstrap]   CONFIG_SATA_AHCI = y
[bootstrap]   CONFIG_NVME_CORE = y
[bootstrap]   CONFIG_USB_XHCI_HCD = y
[bootstrap]   CONFIG_USB_XHCI_PCI = y
[bootstrap] --- hw-аудит: CPU
Architecture:                            x86_64
CPU op-mode(s):                          32-bit, 64-bit
Vendor ID:                               GenuineIntel
Model name:                              Intel(R) Core(TM) i9-10900X CPU @ 3.70GHz
Thread(s) per core:                      2
Core(s) per socket:                      10
Socket(s):                               1
[bootstrap] --- hw-аудит: PCI (сеть/накопители/USB, с привязкой драйверов)
00:14.0 USB controller: Intel Corporation 200 Series/Z370 Chipset Family USB 3.0 xHCI Controller
00:17.0 SATA controller: Intel Corporation 200 Series PCH SATA controller [AHCI mode]
	Kernel driver in use: ahci
00:1f.6 Ethernet controller: Intel Corporation Ethernet Connection (2) I219-V
	Kernel driver in use: e1000e
	Kernel modules: e1000e
02:00.0 USB controller: ASMedia Technology Inc. ASM2142/ASM3142 USB 3.1 Host Controller
	Kernel driver in use: xhci_hcd
	Kernel modules: xhci_pci
05:00.0 Ethernet controller: Realtek Semiconductor Co., Ltd. RTL8125 2.5GbE Controller
	Kernel driver in use: r8169
	Kernel modules: r8169
06:00.0 USB controller: ASMedia Technology Inc. ASM3242 USB 3.2 Host Controller
	Kernel driver in use: xhci_hcd
	Kernel modules: xhci_pci
07:00.0 Non-Volatile memory controller: Kingston Technology Company, Inc. KC3000/FURY Renegade NVMe SSD [E18] (rev 01)
	Kernel driver in use: nvme
[bootstrap] --- hw-аудит: активные модули (первое слово, уникальные)
gpu_unlock nvidia nvidia_drm nvidia_modeset nvidia_uvm
[bootstrap] --- hw-аудит: running kernel
[bootstrap] uname -r: 6.18.68-gentoo
[bootstrap] план реального прогона:
[bootstrap]   1. backup .config
[bootstrap]   2. make localyesconfig
[bootstrap]   3. чистка: LOCALVERSION='', DEBUG_INFO/DEBUG_KERNEL off, CC_OPTIMIZE_FOR_PERFORMANCE=y
[bootstrap]   4. make olddefconfig
[bootstrap]   5. отчёт символов + hw-аудит выше; нормализация и коммит в git
```