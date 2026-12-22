---
name: kernel-update
description: Обновление ядра gentoo-хоста — единственная точка входа. Использовать, когда оператор говорит «обнови ядро на хосту X», «обновление ядра», «kernel update X» или просит сменить/пересобрать ядро gentoo-хоста. Оркестрирует workflow: подготовка ролью (Ansible) → sources через mcp-gentoo → тюнинг конфига и коммит в git → сборка скриптами роли по ssh → гейты валидности → перезагрузка (только с явного согласия оператора) → пост-ребутная валидность → журнал прогона. Мутации хоста — только в рамках разрешения, вызвавшего скилл.
---

# kernel-update — обновление ядра gentoo-хоста

Канонические контракты: specs `system/kernel-config`, `system/boot-layout`,
`system/kernel-update`; workflow-границы — design D6–D8 изменения
`openspec/changes/kernel-update-automation` (после archive — в `openspec/specs/`).
Схемы переменных — `roles/kernel/README.md`, `roles/grub2/README.md`.

Скилл — **единственная точка входа** обновления ядра (spec system/kernel-update):
вне скилла допустимы только read-only-диагностика; вызов скилла = разрешение
на мутации в рамках этого прогона. Правила AGENTS.md (MCP-first, check-first,
разрешение оператора, точечный деплой) продолжают действовать.

Хосты: `ai`, `spc`, `gate` (gentoo-группа). `eee-linux` — offline до 7.4:
скилл отказывается с сообщением «хост недоступен, фаза 7.4».

## Границы: кто что делает

| домен | инструмент | правило |
|---|---|---|
| Пакеты (sources, out-of-tree, firmware/microcode) | mcp-gentoo (MCP) | MCP-first (AGENTS.md правило 1); сессия аудируема (journal) |
| Конфиги хоста (kernel, grub2, dracut) | repo + Ansible | check-first → разрешение → apply (правила 2–4); fs-правка конфигов хоста инструментами MCP запрещена (правило 6) |
| Сборка ядра, dracut, ESP-синк, рендер grub cfg | LLM по ssh скриптами, развёрнутыми ролью в /usr/local/sbin | сборка — не пакетная операция (инструментов MCP для неё нет); исключение задокументировано (D6); в рамках разрешения [0] |
| Перезагрузка | оператор | только явное согласие (шаг [6]); авто-ребут после сборки запрещён |
| Журнал | скилл | `doc/kernel-history/` по TEMPLATE.md — каждый прогон |

Секреты — только `vars/vault.yaml` (AGENTS.md); новых секретов вне vault не
создаём. Pending-конфиги portage (`._cfg*`) при emerge не мержить вслепую —
разрешать только с сохранением live-значений (урок истории 2026-12-20).

## Workflow [0]–[8]

**[0] Оператор: «обнови ядро на X»** — вызов скилла = разрешение на мутации
этого прогона. Зафиксировать основание в журнале.

**[1] Подготовка ролью (Ansible)** — check-first (правило 2):

```
ansible-playbook <deploy-плейбук хоста> --check --diff --limit X --tags kernel
```

Диффы — оператору → разрешение → apply (точечно: `--limit X --tags kernel`).
Роль kernel v2 деплоит: defconfig из git → `/usr/src/linux/.config`;
`/etc/dracut.conf.d/99-home-it.conf`; скрипты в `/usr/local/sbin`
(kernel-bootstrap/build/retention/check-builtins; esp-sync — роль grub2);
`expected-modules.yaml`. В apply встроен built-in чек-лист
(`kernel-check-builtins.sh`): rc=1 — СТОП («развёртывание неуспешно,
сборка не запускается», spec system/kernel-config).

*Примечание фазы 7:* ai не входит в deploy-linux-{servers,workstations} —
транспорт выкатки на ai решается в 7.1 (группа/отдельный плейбук), до того
шаг [1] для ai через существующие плейбуки не выполняется.

**[2] Sources через mcp-gentoo**: `emerge gentoo-sources` (стабильную версию
выбирает MCP); при необходимости — firmware/microcode-пакеты хоста
(sys-kernel/linux-firmware, sys-firmware/intel-microcode / amd-ucode-источник)
и out-of-tree (ниже). Пакетные операции — только MCP (правило 1).

**[3] Анализ диффа конфигов (LLM)**: в дереве `make olddefconfig` +
`diff roles/kernel/defconfig/<host>.config <сгенерированный>` → новые/
удалённые/изменённые символы → предложения по правилам specs
(критичный путь `=y`, политика NOUVEAU по `hardware.video`, hw-аудит) →
**коммит в git** → повторный прогон роли ([1]). Направление хост→git —
только через предложение (коммит LLM/оператора), автосинк запрещён (D3).

**[4] Повторный прогон [1]** — выкатка тюненного конфига на хост.

**[5] Сборка и установка (LLM по ssh, в рамках разрешения [0])**:

1. `/usr/local/sbin/kernel-build.sh` — olddefconfig → make → modules_install
   → установка с buildstamp-именами (vmlinuz/System.map/config/initramfs-
   `<kver>`-`<stamp>`) → dracut → гейты (sha256 дерево==/boot; initramfs
   [1 МБ, 512 МБ]) → retention N=2 (защита fresh-сборки через --protect).
2. Out-of-tree под новое ядро — **через mcp-gentoo**: expectation —
   `/usr/local/share/kernel-update/expected-modules.yaml` (атомы + USE из
   host_vars `kernel.out_of_tree`; USE-флаги фиксируются в repo — spec
   system/kernel-config; package.use оверлеев portage на хост не действуют —
   писать host-side). Гейт: модуль(ы) присутствуют под
   `/lib/modules/<новый-kver>/` (nvidia, gpu_unlock — по expectation).
3. ESP-синк: `/usr/local/sbin/esp-sync.sh --boot-dir /boot --file <...>
   --target <by-id#1> --target <by-id#2>` — sha256-сверка с источником +
   `diff -r` идентичности флешек; расхождение = СТОП пайплайна.
   `--prune` (ротация safety-копий) — ТОЛЬКО после пост-ребутной валидности [8].
4. grub cfg: рендер `roles/grub2/templates/boot/grub/grub.cfg.j2` с фактическими
   именами артефактов (render-time переменные — roles/grub2/README.md) →
   `grub-script-check` → установка на ESP (by-id); recordfail/grubenv.
5. Любой провал гейта → СТОП, без перезагрузки, доклад оператору.

**[6] Перезагрузка — только явное согласие оператора.** Доклад до запроса:
что собрано (версия+buildstamp), какие гейты пройдены, какая fallback-цепочка
(main → esp-fb → safety; recordfail), что будет при неудаче. «Да» → reboot.
«Нет/позже» → прогон завершается без перезагрузки: ядро остаётся в /boot,
default-запись не меняется без отдельного согласия (spec system/kernel-update).

**[7] Пост-ребутная валидность** — чек-лист ниже, read-only.

**[8] Завершение**: успех → журнал `doc/kernel-history/` + коммит конфига
(если [3] не сделал) + ротация ESP (`esp-sync.sh --prune` — теперь можно);
провал → разбор, откат на safety-запись, журнал с причинами (проваленный
прогон фиксируется не менее подробно, чем успешный).

## Гейты валидности (до запроса согласия на перезагрузку)

1. сборка: exit 0 (kernel-build.sh);
2. установка: артефакты с buildstamp-именами в /boot;
3. sha256: дерево (bzImage) == /boot == ESP-копии (гейты kernel-build.sh +
   esp-sync.sh);
4. initramfs: собран (rc=0); `lsinitrd` содержит ключевые модули (btrfs, NIC
   хоста, out-of-tree по expectation); размер в [1 МБ, 512 МБ];
5. out-of-tree: все expectation-модули под `/lib/modules/<новый-kver>/`;
6. grub.cfg: `grub-script-check` на отрендеренном и установленном.

Провал любого гейта — прогон остановлен, перезагрузка не предлагается.

## Пост-ребутный чек-лист (read-only; результат — в журнал)

- [ ] `uname -r` == ожидаемое (версия+buildstamp). НЕ совпало — диагностировать,
      какая запись сработала (serial/консоль, grubenv, записи cfg), доклад
      оператору; план: починка main-записи либо осознанный откат;
- [ ] sha256 работающего ядра == /boot == ESP-копия;
- [ ] dmesg: `microcode: Updated early from ...` (early-fw сработал); нет новых
      error/fail; прошивка NIC грузится (напр. r8169: rtl8125a-3.fw, без -2);
- [ ] модули: lsmod/modinfo (nvidia, gpu_unlock — по expectation); `nvidia-smi`
      (nvidia-хосты); `journalctl -k | grep gpu_unlock` → `gpu_unlock: unlocked`
      (ai); `/proc/cmdline` содержит ожидаемые опции (напр. gpu_unlock.targets);
- [ ] **GPU-окно после FLR**: при gpu_unlock стек nvidia инициализируется ~3 мин
      («немое» окно; /dev/nvidia* появляются позже) — сервисы с GPU-зондом ждут
      (gpu-wait drop-in + nvidia-persistenced на ai — не мешать роли); в окне
      падение GPU-сервиса НЕ считать отказом ядра; проверить после окна;
- [ ] btrfs: device stats нулевые, missing 0;
- [ ] сервисы хоста живы (с учётом GPU-окна); сеть и время синхронизированы;
- [ ] результат чек-листа целиком зафиксирован в журнале.

## Правила by-id (D8)

Любые операции с загрузочными носителями — только по
`/dev/disk/by-id/...` из `host_vars kernel.boot_flashes`. Буквы sdX, порядок
подключения, «последняя подключённая флешка» — запрещены (буквы плавают).
Технические замок: `esp-sync.sh` отвергает не-by-id цели; `kernel-retention.sh`
работает только с boot-каталогом. На ai не путать целевые флешки с livecd
(Kingston DataTraveler 3.0, `4CEDFB77958BE821795B0008` — не трогаем).

## Откат

1. Цепочка grub: main → esp-fb → safety (запись 2 — предыдущее ядро) +
   recordfail (авто-переход на safety при незавершённой загрузке);
2. при провале валидности: перезагрузка → safety-запись (меню или recordfail);
3. git revert правок роли/конфига; старое ядро+initramfs нетронуты до успешной
   пост-ребутной валидности (retention никогда не удаляет safety/current);
4. откат — всегда в журнале, с причинами.

## Журнал

Каждый прогон завершается журналом `doc/kernel-history/ГГГГ-ММ-ДД-<host>-<что>.md`
по [TEMPLATE.md](../../../doc/kernel-history/TEMPLATE.md): дата, хост, тип,
основание, инструменты (MCP-сессии, ssh, ansible-прогоны), шаги, гейты,
чек-лист, статус, откат. Журнал вне repo (AI/ai/history) — артефакт; источник
правды — repo.

## Грабли сборок (из инцидентов 19–20.12)

- **TSC/clock-skew** (ai, firmware-bug): при «Clock skew detected» / аномальных
  mtime («из будущего») в дереве — `make clean` и полная пересборка;
- **пересборка той же версии** — легитимна (правка конфига/firmware): buildstamp
  в именах решает коллизии (D7); `.bak-*`-кладбище недопустимо (spec
  system/boot-layout);
- **dracut — после** мержа firmware/microcode-пакетов (иначе initramfs без
  микрокода — урок 2026-12-19);
- **quirks mcp-gentoo**: `search_files` по content ненадёжен; `inspect_package`
  показывает дефолтные +USE как disabled — авторитетен `pretend`-прогон;
  `pgrep -f "emerge.*..."` внутри ssh-команды матчит саму себя;
- **built-in nouveau не забленить** — только пересборка (грабля 19.12): на
  nvidia-хостах CONFIG_DRM_NOUVEAU обязан быть не =y (проверяет
  kernel-check-builtins.sh на шаге [1]/[4]).

## Инцидентная сверка (задача 6.3)

Каждый пункт инцидентов 2026-12-19/20 (ai) и требований `AI/ai/kernel.md` §1–§9
отображён на правило/проверку repo — сверочная таблица:
[references/incident-map.md](references/incident-map.md). Артефакты вне repo
(`AI/ai/kernel.md`, `AI/ai/history/*.md`, `AI/ai/install-gentoo.md`) остаются
как артефакты; источник правды — этот repo.