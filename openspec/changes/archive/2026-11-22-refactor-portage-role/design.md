# Design

## Контекст

Источник правды при восстановлении — состояние хоста: `/var/db/pkg/*/{USE,IUSE}` (флаги собранных пакетов) и `/etc/portage/package.use/*` (атомарные исключения). Инцидент 2026-11-22 показал: всё, чего нет в данных роли, теряется при первом же прогоне.

## Критерий «общего флага»

Флаг включается в глобальный `USE`, если он включён во **всех** установленных пакетах, у которых он есть в `IUSE`, кроме пакетов, где он явно выключен атомарной записью в `package.use` (например `sys-cluster/ceph -fuse`, `dev-lang/lazarus -gtk`, `sci-libs/hdf5 -threads`). Флаги с 0 включений против глобального включения — противоречие истине, удаляются (`pulseaudio` 0/28 → заменён на `pipewire` 10/10, `savedconfig` 0/7).

## Маппинг USE-EXPAND семейств (не в USE=)

| Семейство | Куда | Значение по данным |
|---|---|---|
| `python_targets_*` | `PYTHON_TARGETS` | `python3_11 12 13 14` |
| `python_single_target_*` | `PYTHON_SINGLE_TARGET` | `python3_13` (66/68) |
| `ruby_targets_*` | `RUBY_TARGETS` | `ruby33` (44/44) |
| `perl_features_ithreads` | `PERL_FEATURES` | `ithreads` (91/91) |
| `guile_single_target_3-0` | `GUILE_SINGLE_TARGET` | `3-0` (6/6) |
| `llvm_targets_*` | `LLVM_TARGETS` | полный список (13/13) |
| `l10n_*` | `L10N` из `linguas` | уже есть |
| `cpu_flags_x86_*` | `CPU_FLAGS_X86` | факт cpuid2cpuflags |
| `abi_x86_*` | `ABI_X86` | `need_32_on_64: yes` (426/426) |
| `video_cards_nvidia` | `VIDEO_CARDS` | host_vars spc |

## Решения

- **Исключения без package.use оставляем глобальными**: `wayland` (off только у freerdp — артефакт не нужен), `opengl` (off у eigen — header-only), `lua` (off у gimp 3) — не вычёркиваем флаги из-за единичных незначимых пакетов; глобальный `wayland` — цель миграции.
- **X/`xcb`/`xkb`/`xinerama`**: off-пакетов 0 (X на 133/133) — артефакты X11 (lightdm, awesome) живы по воле пользователя, семейство не трогаем.
- **nvenc**: в истине включён у всех eligible (nvidia хоста) → убран из `disabled` в defaults, добавлен в `host_vars/spc` (per-host, другие хосты не затрагиваем).
- **python3_11** включён в `PYTHON_TARGETS`: общий по критерию (17/17); portage сам пересекает список с `PYTHON_COMPAT` ebuild'ов, старых сборок это не ломает.
- **Мировой ребилд не запускается**: роль вызывает emerge только по списку пакетов с `--noreplace --update`; перестройка под новые флаги — осознанный `emerge -uDU --newuse` пользователя.
- **layman**: запись `{ name: app-portage/layman, state: absent }` в `packages` (механизм `install_package` умеет absent: чистит use/keyword-строки и сносит пакет) — на gate/wpc/eee removal случится при их следующем деплое portage роли; сейчас туда не деплоим.
- **Сопутствующие починки по ходу**: `CPU_FLAGS_X86` лишён токена `*/*` (новый формат cpuid2cpuflags); удалён `dev-python/passlib` из `roles/packages` (нет в дереве, валил деплой); удалены мёртвые переменные php/dotnet и `source /var/lib/layman/make.conf`.

## Верификация

`--limit spc --tags portage`: прогон 1 (changed=4, упал на passlib) → фикс → прогон 2 (changed=1, logrotate-дрейф) → прогон 3 (**changed=0**); `emerge --pretend` резолвится; `emerge --info` PYTHON/CPU валидны; `test_secret_policy` + unittests (39) OK.
