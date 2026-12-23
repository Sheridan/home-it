# Design

## Context

Мотивация — в `proposal.md`. Здесь — текущее состояние и ограничения, из которых выводятся решения.

**Три живые загрузочные модели (инспекция 2026-12-22, read-only):**

| | spc | gate | ai |
|---|---|---|---|
| Прошивка | UEFI (OVMF-класс) | BIOS | UEFI |
| Флешки | 2×57.7G vfat, полная копия /boot на каждой | JetFlash 1.9G ext2 /boot + shadow 3.7G (назначение уточнить) | 2×7.5G vfat ESP, копии kernel+initramfs |
| Ядро live | на ESP (btrfs-копия протухла с июня) | на флешке | на btrfs /boot + ESP-копии |
| grub.cfg | grub-mkconfig на ESP; на btrfs — мёртвая копия | grub-mkconfig на ext2 /boot | рукописный, 3+1 записей, «фикс загрузки 2026-12-19» |
| initramfs | dracut (кастомные имена с timestamp) | genkernel-next | dracut full (hostonly=no), 141 МБ с gpu-unlock |
| Имена ядер | vmlinuz-<ver>-<localver>-<ts> (~30 шт., кладбище) | vmlinuz-<ver>-<localver> | kernel-<ver> + .bak-* |
| /etc/default/grub | managed ролью grub2 | managed ролью grub2 | венilla (роль не применялась) |
| Out-of-tree | nvidia | — | nvidia + gpu_unlock (ebuild из babylon_5) |
| Ручной процесс | /usr/src/build*.sh, sync_and_install.sh (hardcoded by-id) | старые скрипты + genkernel | AI/ai/kernel.md + history/*.md (агентский журнал) |

**Инцидент 2026-12-19/20 на ai (полная хроника: `AI/ai/history/`)** — главный источник граблей:

1. GRUB читает btrfs с уровня FS-tree (subvolid=5); `/boot` внутри подтома `root` (ID 256) невидим → main-запись вечно падала `file not found` → GRUB **молча** перешагивал на ESP-fallback. Система грузилась с ESP с самой установки; после фикса (`btrfs subvolume set-default 256` + GRUB 2.16 subvolume-aware) какой путь грузит — **не проверено**.
2. Вопрос «читает ли GRUB 2.16 multi-device btrfs RAID1 / block-group-tree» помечен в истории как непроверенный.
3. Built-in драйвер (CONFIG_DRM_NOUVEAU=y из localyesconfig) нельзя забленить — только пересборка ядра.
4. ESP-копии ядер — спасательный круг, фактически использовавшийся при загрузке; kernel.md §5 закрепляет их как часть процедуры обновления.
5. Буквы USB-флешек и порты плавают — операции только по серийнику/by-id (kernel.md §0).
6. nvidia-drivers: USE `-X -tools` явно (по умолчанию тянет GTK-стек); ветка 595+ — Open Kernel Module (GSP).
7. gpu-unlock: initramfs 54→141 МБ (gsp-прошивки 84+29 МБ) — легитимно; после FLR ~3 мин «немого» GPU — сервисы с GPU-зондом должны ждать (митигация: gpu-wait drop-in + nvidia-persistenced).
8. Rebuild при неизменной версии ядра → коллизии имён, `.bak-*`-кладбище.

**Ограничения репозитория (AGENTS.md / workflow/llm-operations):** MCP-first для пакетов; check-first перед apply; явное разрешение оператора на мутации; точечный деплой; конфиги хоста — только через repo+Ansible; ад-hoc read-only допустим.

**Инфраструктура тестов:** spc — KVM (`/dev/kvm`, пользователь в группе kvm), qemu-system-x86_64 + qemu-img + OVMF (`edk2-x86_64-code.fd`) установлены, 16 ядер. libvirt нет и не нужно.

## Goals / Non-Goals

**Goals:**

- Единая загрузочная схема и процесс обновления ядра для всех gentoo-хостов (ai, spc, gate; eee-linux — когда будет online), управляемые из repo.
- Конфигурация ядра — код в git: читаемые диффы, детерминированное развёртывание, анализ изменений между версиями ядра.
- Безопасность: fallback-цепочка на каждом уровне (запись grub → ESP-копии → recordfail → живое ядро до перезагрузки), физический доступ к хостам — минуты.
- Полигон tests/qemu, где каждый сценарий отказа проверяется до раскатки на живые хосты; матрица T1–T8 зелёная — условие миграции хоста.
- Скилл `kernel-update` как единственная точка входа, с журналом прогона по образцу AI/ai/history.

**Non-Goals:**

- Не трогаем не-gentoo хосты, не ядро-смежные роли (firewall/nftables и пр. — только в части «что должно быть вкопчено в ядро», через фрагменты конфига).
- Не миграция на secure boot, UKI, systemd-boot — grub остаётся.
- Не оптимизация initramfs-размера (141 МБ на ESP 7.5G — приемлемо; контроль только sanity-порогом).
- Не управление пользователями ssh хостов (только точечная правка ansible_user для ai).
- Не qemu-инфраструктура «промышленного» уровня (libvirt, кластер, CI-gating) — достаточно локальных скриптов на spc.

## Decisions

### D1. Загрузочная схема: вариант C+ (ESP = загрузчик + синхронные копии, /boot на btrfs — источник правды)

Отброшены варианты A-чистый («флешка write-once, ядра только на btrfs») и B-формализованный («автономная копия на флешке, как сейчас на spc»). Решение C+ принято потому, что инцидент 19.12 **доказал** ценность ESP-копий: именно они грузили систему, когда main-запись не работала. write-once ESP снизил бы живучесть ради красоты.

Схема на хост:

```text
UEFI:  прошивка -> ESP флешки (#1/#2, by-id) -> GRUB EFI
         -> цепочка записей:
            0: main   — ядро+initramfs из /boot на btrfs (search --fs-uuid пула)
            1: esp-fb  — копии kernel+initramfs на той же ESP
            2: safety — предыдущее ядро+initramfs (btrfs или ESP)
            3..N: спец-варианты (напр. module_blacklist=gpu_unlock)
         -> initramfs (dracut): сборка btrfs-пула -> mount subvol=root -> switch_root
BIOS (gate): MBR/core.img на флешке (+ малый раздел, если gap не влезает) -> та же цепочка
recordfail: при неудачной загрузке default переключается на safety-запись
```

- Один grub.cfg — генерируемый (роль/скилл), НЕ рукописный; рукописный ai-cfg — прототип, содержание забираем, форму заменяем.
- Синхронизация ESP — часть процесса обновления (роль/скилл): mount по очереди по by-id, rsync копий, `diff -r` ESP#1↔#2 = IDENTICAL, sha256 сверка btrfs↔ESP.
- Обе флешки — идентичные копии (отказ одной не критичен).

### D2. GRUB↔btrfs-subvol: три кандидата, выбор — эмпирически (T7), предпочтение (a)

| Вариант | Механика | Плюсы | Минусы |
|---|---|---|---|
| (a) верхнеуровневый подтом `boot` | пул: subvol `root` + subvol `boot` (монтируется в /boot) | GRUB видит /boot с FS-tree всегда; нет зависимости от default-subvol и версии GRUB; изоляция для retention/снапшотов | миграция разметки на всех хостах |
| (b) путь `/root/boot/...` | /boot — каталог внутри subvol root; grub-пути с префиксом подтома | работает сегодня на spc; нулевая миграция разметки | неочевидно; ломается при переименовании/пересоздании подтома; зависимость от того, что subvol виден на FS-tree |
| (c) set-default 256 | /boot внутри root-subvol, default subvol = root | текущий фикс ai | хрупко: зависит от состояния default-subvol и subvolume-aware GRUB 2.16; на ai main-путь **не проверен** |

Решение: в qemu (T7) проверяются все три на multi-device raid1 (и при возможности block-group-tree); победитель — по критерию «GRUB reliably видит ядро с FS-tree, без скрытых состояний». Предпочтение (a); (b) — запасной, если (a) всё-таки капризничает на RAID1. На живых хостах вариант выбирается после T7; миграция на (a) — часть фазы хоста.

### D3. Конфигурация ядра: defconfig-в-git, bootstrap localyesconfig, однонаправленное развёртывание

- Хранение: `roles/kernel/defconfig/<host>.config` — полный нормализованный `.config` (сортировка Kconfig, исключение volatile: `CONFIG_BUILD_SALT` и подобные). Альтернатива «base + фрагменты» отклонена: при четырёх хостах и политике «почти всё =y» полный файл проще верифицировать (`scripts/config --state`), а диффы и так читаемы после нормализации; фрагменты вернёмся, если diff-шум станет мешать.
- Bootstrap нового хоста/мажора: `make localyesconfig` с живой системы (как на ai) + чистка (LOCALVERSION → "", debug-опции off, `CC_OPTIMIZE_FOR_PERFORMANCE=y`) + hw-аудит (lspci/lscpu/активные драйверы → обязательный список =y) → коммит в git.
- Развёртывание: роль кладёт конфиг, `make olddefconfig` — добивает символы новой версии ядра. **Git — источник правды; хост не мутирует конфиг в обход repo.**
- Шаг [3] workflow (анализ диффа версий): `make olddefconfig` + diff сохранённого vs порождённого → новые/удалённые символы → LLM предлагает правки → коммит в git → повторная выкатка роли. Направление хост→git только через предложение в repo (коммит LLM/оператора), не через автосинк.

### D4. Политика built-in vs модуль

- Критический путь загрузки — `=y`: BTRFS_FS, контроллеры SATA/NVMe/USB-xHCI, NIC хоста, дежурные файловые системы. Проверка — явный чек-лист в роли (`scripts/config --state` после olddefconfig), падение при отсутствии.
- Optional-драйверы (nouveau и пр.) — модулем или исключены, по `hardware.video` хоста: nvidia-хосты → NOUVEAU=n (built-in nouveau нельзя забленить — грабли инцидента); nouveau-хосты (gate) → NOUVEAU=m.
- Out-of-tree (nvidia-drivers, gpu-unlock) — всегда модули; пересборка под новое ядро — шаг [5] workflow через MCP (`emerge` + `@module-rebuild`), per-host список в vars хоста.

### D5. initramfs: dracut везде, конфиг — под управлением роли

- gate мигрирует с genkernel на dracut (genkernel-next устарел; единый инструмент на всех хостах).
- Per-host `dracut.conf.d` из роли: на ai действует full-режим (`hostonly="no"`) — принят как есть (универсальность важнее размера; 141 МБ легитимны из-за gpu-unlock firmware); для остальных хостов стартовый режим — full, hostonly-оптимизация позже при явной нужде.
- `early_microcode=yes` (пакет intel-microcode/amd-ucode per-host), `add_drivers`/`force_drivers` — из per-host vars (btrfs везде; gpu_unlock — ai).
- Sanity-гейт валидности шага [5]: initramfs собирается (exit 0), `lsinitrd` содержит ключевые модули, размер в пределах [1 МБ, 512 МБ] — вне диапазона стоп и доклад оператору.

### D6. Границы workflow и скилла

```text
[0] оператор: «обнови ядро на X»  — вызов скилла = разрешение на мутации этого прогона
[1] ansible: роль kernel(+grub2/dracut) — check-first → apply   (конфиги, скрипты, dracut.conf.d)
[2] mcp-gentoo: emerge gentoo-sources (стабильная версия — выберет MCP)
[3] LLM: анализ диффа конфигов (olddefconfig vs git) → тюнинг → коммит в git → снова роль kernel
[4] (в рамках [1] повторно)
[5] LLM: сборка (make, modules_install) → dracut → ESP-синк → grub cfg → sanity-гейты D5
    → out-of-tree модули под новое ядро (MCP emerge)
[6] оператор: явное «перезагружать» (скилл докладывает: что собрано, чем проверено, что fallback)
[7] reboot → пост-ребутная валидность по чек-листу (D7)
[8] успех → журнал прогона + коммит конфига (если [3] не сделал) / провал → разбор, откат
```

- Сборка ядра — не пакетная операция: MCP-инструментов для неё нет (зафиксировано в AI/ai/history), выполняется LLM через ssh скриптами, развёрнутыми ролью [1] — в рамках разрешения [0]. Это исключение документируется в скилле явно, чтобы не конфликтовало с MCP-first (который касается emerge).
- Скилл ведёт журнал прогона (markdown по образцу AI/ai/history: дата, хост, тип, основание, инструменты, статус, что сделано, проверка) — в `docs/kernel-history/` или рядом со скиллом; решение за tasks, содержимое — обязательно.
- Чек-лист пост-ребутной валидности (формализуем из AI/ai/history): `uname -r` == ожидаемое; sha256 работающего ядра == /boot == ESP-копия; microcode early-updated; dmesg без новых error/fail; ключевые модули (nvidia/gpu_unlock если применимо); btrfs device stats; сервисы хоста (включая GPU-окно после FLR — не стартовать GPU-зонды раньше готовности); сеть/chrony живы.

### D7. Retention, именование, fallback-механика

- Именование: `vmlinuz-<полная-версия>-<buildstamp>` / `initramfs-<...>.img` (buildstamp — как в spc-процессе, решает коллизии rebuild'ов одной версии — грабля инцидента). `CONFIG_LOCALVERSION` → "" (единый стиль ai; per-host suffix не нужен, /boot и так per-host). Legacy-имена spc-кладбища — под чистку фаза spc.
- Retention: N=2 последних билда + предыдущая версия как safety (запись 2 цепочки). Удаление — только через роль/скилл, никогда не перезаписывать safety-копии на ESP.
- Fallback — два эшелона: (1) цепочка записей grub (main → ESP-fresh → ESP/old safety → спец); GRUB при file-not-found автоматически перешагивает на следующую запись (поведение, наблюдённое в инциденте, — используем осознанно); (2) `recordfail` — при панике/ зависшей загрузке default переключается на safety-запись. grubenv на ESP — хранилище recordfail-состояния.
- esp-cfg генерит роль/скилл из шаблона с per-host params (cmdline options, спец-записи, серийники флешек) — рукописное писание cfg запрещено правилом.

### D8. Резолв устройств: только by-id/серийник

Все операции с флешками (разметка, grub-install, rsync, mount) — по `/dev/disk/by-id/usb-*<serial>*` или lsblk-серийнику из host_vars (серийники хостов уже зафиксированы в AI/ai/kernel.md §2; для spc/gate снять и занести в host_vars). Буквы sdX и «последние подключённые» — запрещены. Правило распространяется и на qemu-полигон (там серийники виртуальные, см. D9).

### D9. qemu-полигон: архитектура

**Layout:**

```text
tests/
  modules/            ← переезд python-тестов (+__init__.py); правки hooks/pre-commit, AGENTS.md
  qemu/
    topologies/       ← per host-model yaml: firmware (ovmf|seabios), пул (2-3 диска raid1),
                         флешки (серийники QTST-*), RAM 8G, CPU 6, livecd ref
    guest/            ← гостевые скрипты (bake-шаги, rescue-утилиты) — все с require_qemu()
    scripts/
      lib/            ← require_qemu()/require_host(), общие функции
      fetch-livecd.sh bake.sh run.sh clean.sh matrix.sh
.qemu/                ← gitignore: iso/, base/<model>/, runs/<id>/
```

- **Fully virtual:** диски — только qcow2-файлы в `.qemu/`; USB — эмулированный xhci; GPU нет; сеть — slirp NAT + hostfwd (ssh гостя с хоста: `localhost:<port>`), никаких bridge/tap; KVM — единственное «железо» (виртуализация CPU), подтверждено оператором.
- **Ресурсы:** 6 ядер, 8 ГБ RAM; пул — 2–3 диска raid1 (sparse 20–40G); флешки 1–2G.
- **Bake (один раз на host-model):** `bake.sh` → livecd ISO (скачивается по URL+sha из конфига топологии) → старт → разметка → btrfs raid1 → stage3 → chroot → базовая установка (по рецепту install-gentoo.md) → ядро (полная сборка в госте, KVM) → dracut → grub на обе флешки → **manifest.yaml** (версии, sha256, серийники, состояние subvol, default) → базы делаются RO. Bake идемпотентен и воспроизводим из repo.
- **Прогон:** `run.sh <test-id>` → фабрика overlay-файлов из баз (`qemu-img create -b base -F qcow2`) → qemu с serial.sock + qmp.sock + serial.log → генерация inventory (`.qemu/runs/<id>/inventory.ini`: guest по localhost:hostfwd) → прогон сценария (ansible-роли/плейбуки как проверяемый объект; шаги скилла) → reboot через QMP → проверки → report.json → по окончании overlay'и **остаются** (артефакт для разбора) или удаляются (`clean.sh` = откат к базе).
- **Доступ мимо ssh:** serial-сокет (консоль: boot messages, grub-меню — посылка клавиш, shell livecd; guest cmdline содержит `console=ttyS0`) + QMP-сокет (poweroff/reset, boot order — загрузка с livecd, «извлечение» флешки). VNC-unix — опционально для человека.
- **Guards (безопасность хоста):**
  - `require_qemu()` — первой строкой всех guest-скриптов: `/sys/class/dmi/id/sys_vendor == "QEMU"` ИЛИ `systemd-detect-virt != none`; иначе — «Этот скрипт предназначен для запуска внутри qemu», exit 1.
  - Второй замок: деструктивные операции guest-скриптов — только на устройствах с тестовыми серийниками (паттерн `QTST-`, задаётся в манифесте прогона); на реальном хосте таких дисков нет.
  - `require_host()` — симметрично для bake/run/clean: падение, если запущены внутри QEMU-guest.
  - Никаких `/dev/sdX` и hardcoded путей дисков — только резолв по серийнику из манифеста.
- **Доставка guest-скриптов:** tools-vdisk (qcow2 из `tests/qemu/guest/`, собирается в начале прогона; эмулированный контроллер) — основной канал (работает и на livecd, где нет ssh); fallback — закачка по serial.
- **qemu ≠ плейбуки:** жизненный цикл полигона — самостоятельные bash-скрипты; ansible подключается только как consumer (прогон ролей на гостя через генеримый inventory). В inventory.ini репозитория qemu-гости не добавляются.
- **Divergences от prod (документировать в скилле/дизайне):** `console=ttyS0` в test-cmdline; `GRUB_TERMINAL="console serial"`; урезанный пул; нет GPU/nvidia-ветки (проверяется только конфигурационно); initramfs без nvidia/gpu-unlock firmware.
- **Тест-матрица:** T1 штатное обновление; T2 main-запись сломана → авто-fallback ESP; T3 panic → recordfail → safety; T4 одна флешка извлечена (QMP) → загрузка со второй; T5 пул degraded (диск отвязан) → raid1 грузит; T6 N обновлений подряд → retention работает, safety валиден; T7 GRUB↔btrfs-subvol: варианты (a)/(b)/(c) из D2 — выбор победителя; T8 ядро не грузится → livecd → диагностика → chroot-фикс (rescue-пайплайн).

### D10. Порядок миграции хостов (канареечный)

1. **tests/qemu + matrix зелёная** — предусловие любой миграции.
2. **ai** — уже ближе всех к целевой схеме: заменить рукописный cfg генерируемым, проверить main-путь (T7-итог), ansible_user root, retention-чистка .bak. Минимальный риск, максимальная польза.
3. **spc** — чистка кладбища /boot и /usr/src по retention, унификация имён, миграция grub на генерируемую цепочку, removal rsync-скриптов (заменяет роль).
4. **gate** — BIOS-ветка: core.img-размещение, миграция ext2 /boot → btrfs, genkernel → dracut. Самая рискованная — только после успешной qemu-BIOS-эмуляции и только с оператором «у монитора».
5. **eee-linux** — когда будет online: снять топологию, вкатить по той же схеме.

Откат каждой фазы: старое ядро+cfg сохраняются (safety-запись), revert = выбор safety-записи + откат роли git-revert.

### D11. Точечные правки репозитория по находкам

- `host_vars/ai/`: `ansible_user: root` (на ai нет пользователя sheridan; root-ключ spc уже в authorized_keys; ssh от sheridan@ai — тупик, проверено). Долгосрочное управление ssh-пользователями — вне scope.
- AI/ai/kernel.md + history/*.md — absorbed: содержание (требования к ядру, by-id-правило, ESP-процедура, чек-листы) переезжает в роль/скилл/specs; вне-repo журнал остаётся как артефакт, но источником правды становится repo.
- Серийники флешек spc/gate — снять read-only и занести в host_vars (для ai уже есть в kernel.md §2).

## Risks / Trade-offs

- [Миграция грузит хост «в никуда» (grub/btrfs не те)] → qemu-матрица T1–T8 как предусловие; fallback-цепочка D7; физический доступ — минуты; канареечный порядок D10; оператор у монитора на gate.
- [GRUB не читает multi-device btrfs RAID1 / block-group-tree (не проверено никогда)] → T7 в qemu до любой миграции; вариант (a) boot-подтом как наиболее предсказуемый для GRUB.
- [ESP-копии рассинхронизировались (drift — уже случался на spc)] → единственная генерируемая точка cfg + sha256/diff -r сверка в шаге [5]; расхождение = стоп пайплайна.
- [nvidia/gpu_unlock не пересобрался под новое ядро → графический стек/вычисления мертвы после ребута] → emerge out-of-tree до перезагрузки (шаг [5], MCP); пост-ребутная проверка nvidia-smi/gpu_unlock в чек-листе; safety-запись со старым ядром.
- [ESP gate (1.9G) не хватит на копии+retention] → замер в фазе gate; при нехватке — замена флешки (дешёвое действие) или ретенция N=1 для gate.
- [Скилл мутирует хост вне ansible (сборка по ssh)] → разрешение [0] покрывает прогон; все шаги логируются в журнал; конфиги — только через repo+роль (правило AGENTS.md не нарушается: сборка не «конфиг хоста»).
- [Пост-ребутное «немого» GPU-окно (ai, ~3 мин после FLR) роняет сервисы] → чек-лист валидности ждёт готовности GPU; gpu-wait drop-in уже применён на ai — Rolle не мешает.
- [qemu-сборка ядра медленная / полигон отбирает время] → KVM; полная сборка только на bake, в прогонах — инкремент; warm-дерево в базе.
- [Guard обходится (человек запускает guest-скрипт на живом хосте)] → второй замок (серийники QTST-* физически отсутствуют на реальном железе) + require_host на хост-скриптах + запрет sdX.
- [TSC/clock-skew на ai (firmware-bug) ломает инкрементальные сборки в qemu] → в qemu-топологиях clock skew не эмулируется; на живых хостах — make clean при аномалиях (опыт инцидента).

## Migration Plan

Фазы (каждая — отдельный apply с check-first и разрешением оператора):

1. **Repo-phase (без хостов):** переезд tests/modules + hooks/AGENTS; роль kernel v2; шаблон grub-cfg; скилл kernel-update; tests/qemu + bake + matrix.
2. **ai-phase:** ansible_user; генерируемый cfg; retention-чистка; проверка main-пути после ребута (согласованно с оператором).
3. **spc-phase:** чистка /boot и /usr/src; унификация; миграция grub; удаление ручных скриптов.
4. **gate-phase:** dracut; btrfs /boot; core.img; генерируемый cfg; только после зелёной BIOS-эмуляции.
5. **eee-linux-phase:** по факту появления хоста.

Rollback каждой фазы: safety-запись grub (старое ядро цела) + git-revert роли + возврат к предыдущим cfg/копиям на ESP (сохраняются до успешной пост-ребутной валидности).

## Open Questions

- Точный механизм placement core.img для BIOS-gate (MBR-gap vs малый раздел) — решается в фазе gate по результатам qemu-эмуляции; на specs не влияет.
- Размер пула в qemu (2 vs 3 диска) — косметика полигона.
- Место журнала прогона скилла (`docs/kernel-history/` vs `.opencode/skills/kernel-update/history/`) — выбрать в tasks.
- Топология eee-linux — unknown до online; не блокирует ничего кроме фазы 5.

## Апендикс A. Итог T7 — GRUB↔btrfs-subvol (2026-12-23, qemu-полигон, топология ai)

Эксперимент (задача 5.7, D2): три кандидата на multi-device raid1, база buildstamp
2026_12_23-08_49_48 (block-group-tree: нет — на этой базе не протестирован).

| Кандидат | Схема | Итог |
|---|---|---|
| (a) | верхнеуровневый подтом `boot` — GRUB: `($root)/boot/...` | **boot-ok** |
| (b) | `/boot` каталог внутри подтома root — GRUB: `($root)/root/boot/...` (базовая схема) | **boot-ok** |
| (c) | `set-default 256` — GRUB читает FS-tree | **boot-fail** (загрузился esp-fb: GRUB игнорирует default-subvol) |

**Победитель по критерию D2 («GRUB reliably видит ядро с FS-tree без скрытых состояний»)
и предпочтению — (a):** GRUB всегда видит /boot с FS-tree (верхнеуровневый подтом), нет
зависимости от default-subvol и от видимости подтома на FS-tree, изоляция для
retention/снапшотов. (a) не капризничала на RAID1 → (b) остаётся подтверждённым
рабочим запасным.

**(b)** — текущая схема базы и прода (spc работает сегодня): нулевая миграция разметки,
но есть зависимости (видимость подтома на FS-tree; ломается при переименовании/
пересоздании подтома).

**(c)** — провалился ожидаемо (скрытое состояние: default-subvol не действует на GRUB
2.16, читающего FS-tree).

Прод: выбор варианта и миграция на (a) (верхнеуровневый boot-подтом + fstab-монтирование
в /boot на каждом хосте) — фаза 7 по хостам (D2: «миграция на (a) — часть фазы хоста»).
Полигонная база остаётся на (b) до миграции. Артефакт: `.qemu/runs/T7/t7-results.txt`.