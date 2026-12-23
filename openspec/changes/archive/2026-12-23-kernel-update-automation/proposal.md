# Proposal

## Why

Обновление ядра на gentoo-хостах сейчас — полностью ручная операция по ad-hoc-скриптам (`/usr/src/build*.sh`, `sync_and_install.sh`, рукописный `grub.cfg` на ESP), самая опасная для системы. На трёх живых хостах — три разные загрузочные конфигурации (spc: полная копия /boot на ESP + кладбище ~30 ядер и протухший btrfs-копия grub.cfg; gate: BIOS + ext2 /boot на USB + genkernel; ai: UEFI + /boot на btrfs + рукописный cfg с fallback-цепочкой). Инцидент 2026-12-19/20 на ai показал главный класс отказов: GRUB читает btrfs с уровня FS-tree, `/boot` внутри подтома `root` для него невидим — основная загрузочная запись молча падала, и система с самой установки грузилась с ESP-fallback; какой путь грузит на самом деле — непонятно и не проверяется. Инцидент уже задокументирован (`/home/sheridan/AI/ai/kernel.md`, `history/*.md`) и содержит готовые чек-листы валидации — но живёт вне репозитория и не автоматизирован.

## What Changes

- **Новый скилл `kernel-update`** (`.opencode/skills/kernel-update/`) — единственная точка входа «обнови ядро на хосту X»; оркестрирует workflow: подготовка ролью → emerge sources через mcp-gentoo → анализ диффа конфигов → тюнинг и коммит конфига в git → повторная выкатка роли → сборка/установка ядра и initramfs → перезагрузка с явного согласия оператора → пост-ребутная валидность → откат/fallback. Скилл ведёт журнал прогона по образцу `history/`-файлов.
- **Переписывается роль `kernel`**: конфигурация ядра живёт в git (нормализованный defconfig + per-host фрагменты, bootstrap через `localyesconfig`), dracut-конфиги под управлением роли (вместо genkernel), скрипты сборки — идемпотентные, retention N=2 ядер вместо кладбища, политика out-of-tree модулей (nvidia, gpu_unlock) per-host.
- **Унифицированная загрузочная схема (вариант C+)** для всех gentoo-хостов: ESP на флешках = загрузчик + синхронизируемые копии kernel+initramfs (fallback-слой); `/boot` на btrfs — единственный источник правды; генерируемая цепочка записей grub.cfg (main btrfs → ESP-новое → ESP-старое-страховка → спец-варианты); `recordfail`-авто-fallback; все операции с флешками только по by-id/серийнику. Разрешение открытого вопроса GRUB↔btrfs-subvol (boot-подтом vs `/root/boot`-путь vs set-default) — эмпирически в qemu-полигоне (T7).
- **qemu-полигон `tests/qemu/`** (git): fully-virtual эмуляция (KVM, slirp+hostfwd, ноль passthrough), bake базовых образов с gentoo livecd, overlay-откат, доступ мимо ssh (serial+QMP сокеты), guard-проверки «скрипт только для qemu» с allowlist дисков по виртуальным серийникам, тест-матрица T1–T8 (штатное обновление, сломанная main-запись, panic+recordfail, смерть флешки, degraded pool, retention, GRUB-subvol, livecd-rescue). qemu-жизненный цикл — самостоятельные скрипты, не плейбуки; ansible используется как проверяемый объект через генеримый inventory.
- **Переезд `tests/*.py → tests/modules/`** + правки `hooks/pre-commit` и `AGENTS.md` (путь `tests.modules.test_secret_policy`).
- **Правки репозитория по находкам инспекции**: `ansible_user: root` для ai в inventory (на ai нет пользователя sheridan; root-ключ с spc уже в authorized_keys); absorption `AI/ai/kernel.md` и post-reboot чек-листов в роль/скилл (вне репозитория они больше не источник правды).
- **BREAKING (для хостов, не для repo)**: миграция gate с BIOS+ext2 /boot на USB-флешке на единую схему (отдельная фаза, после обкатки на UEFI-хостах); удаление кладбища ядер на spc по retention-политике; замена genkernel на dracut на gate.

## Capabilities

### New Capabilities

- `system/kernel-config`: конфигурация ядра как код — нормализованные defconfig+фрагменты в git, bootstrap per-host, развёртывание ролью, диффы между версиями ядра, политика built-in vs модуль (критический путь =y; optional-драйверы по `hardware.video`; out-of-tree всегда модули).
- `system/boot-layout`: единая загрузочная схема gentoo-хостов — ESP (загрузчик + синхронные копии ядер), /boot на btrfs как источник правды, генерируемая цепочка grub.cfg с recordfail, retention ядер и initramfs, резолв устройств только по by-id/серийнику, UEFI/BIOS-ветки.
- `system/kernel-update`: процесс обновления ядра — скилл как единственная точка входа, границы ответственности (mcp-gentoo — пакеты, ansible — конфиги, LLM — сборка и суждения, оператор — перезагрузка и согласие), пост-ребутная валидность по чек-листу, откат и fallback, журнал прогона.
- `tests/qemu-testbed`: qemu-полигон в репозитории — fully-virtual-изоляция, guard-проверки гостевых/хостовых скриптов, bake с livecd и manifest согласованности, overlay-откат, доступ мимо ssh (serial/QMP), тест-матрица сценариев отказа, интеграция с прогоном ролей/плейбуков через генеримый inventory.

### Modified Capabilities

(нет — `workflow/llm-operations`, `system/mcp-gentoo`, `system/package-manifest` остаются действующими как есть; скилл `kernel-update` работает внутри их правил, а не меняет их.)

## Impact

- `roles/kernel/` — переработка (конфиги из git, dracut, retention, скрипты сборки); `roles/grub2/` — генерация цепочки записей, recordfail, ESP-синхронизация; возможно новая роль `dracut` или включение в kernel.
- `host_vars/*` — per-host kernel-переменные (фрагменты конфига, серийники флешек, out-of-tree модули, topology для qemu); `inventory.ini` — ansible_user для ai.
- `tests/` — переезд модулей, новый `tests/qemu/`; `.gitignore` — `.qemu/`.
- `hooks/pre-commit`, `AGENTS.md` — путь к secret-политике тесту.
- `.opencode/skills/kernel-update/` — новый скилл.
- Хосты (отдельные фазы apply, каждая с check-first и разрешением оператора): spc — чистка /boot и миграция на единую схему; gate — миграция загрузочной схемы (BIOS-ветка, самая рискованная); ai — приведение grub.cfg к генерируемому, проверка main-пути загрузки.
- Зависимости: qemu/KVM/OVMF на spc (уже есть), gentoo livecd ISO (скачивается скриптом, лежит в `.qemu/iso/`).