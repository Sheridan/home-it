# Tasks

## 1. Данные состояния (источник правды)

- [x] 1.1 Сбор `/var/db/pkg/*/{USE,IUSE}`, `package.use/*` на spc; расчёт общих флагов и USE-EXPAND семейств
- [x] 1.2 Критерий: флаг общий, если включён во всех eligible-пакетах, кроме атомарно выключенных в package.use; разбор исключений (fuse/gtk/ldap/network/threads — атомарные есть; pulseaudio 0/28, savedconfig 0/7 — противоречат)
- [x] 1.3 Проверка wayland (42/43, исключение freerdp — артефакт, глобальным остаётся) и X-семейства (off=0 — не трогать, X-артефакты живы по решению пользователя)

## 2. Роль portage

- [x] 2.1 layman: запись в `packages` → `state: absent`; удалён `stat` layman.conf из `tasks/main.yaml`; удалён `source /var/lib/layman/make.conf` из шаблона
- [x] 2.2 Python: `single: python3_13`, `enabled: python3_11..14`; раскомментированы `PYTHON_TARGETS`/`PYTHON_SINGLE_TARGET` в шаблоне
- [x] 2.3 Ruby `ruby33`; `PERL_FEATURES="ithreads"`, `GUILE_SINGLE_TARGET="3-0"`, `LLVM_TARGETS` (полный список) — новые переменные и строки шаблона; удалены мёртвые php/dotnet defaults и строки
- [x] 2.4 USE: новый блок `use.enabled.common` (36 общих флагов: nls, ssl, pam, acl, qt6, vulkan, openmp, multilib и т.д.); `webp` раскомментирован; `pulseaudio` → `pipewire`; `savedconfig` удалён из main; `nvenc` убран из disabled defaults
- [x] 2.5 `CPU_FLAGS_X86`: sed фильтрация токена `*/*` (новый формат cpuid2cpuflags)

## 3. Хост-данные

- [x] 3.1 `host_vars/spc/portage.yaml`: nvenc в enabled hardware (nvidia-хост); пути ceph portdir/distdir уже зафиксированы ранее
- [x] 3.2 `roles/packages`: удалён `dev-python/passlib` (нет в дереве, валил деплой)

## 4. Деплой и верификация (только `--limit spc --tags portage`)

- [x] 4.1 `--check --diff`: дифф make.conf подтверждён (общие флаги, таргеты, без layman/pulseaudio/savedconfig)
- [x] 4.2 Реальный прогон 1: make.conf обновлён; падение на passlib → фикс 3.2; прогон 2: changed=1 (одноразовый logrotate-дрейф); прогон 3: **changed=0**
- [x] 4.3 Хост: make.conf валиден (`emerge --pretend` резолвится, `emerge --info` PYTHON/CPU корректны), layman не установлен
- [x] 4.4 Репозиторий: `test_secret_policy` OK, `unittest discover` 39 OK

## 5. Отложено на следующий деплой других хостов

- [x] 5.1 gate/wpc/eee-linux: удаление layman отложено — хосты выключены; механизм `state: absent` в роли, снесётся при их следующем прогоне (решение пользователя 2026-11-22)
