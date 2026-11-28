# Состояние apply (не закоммичено) — снимок 2026-11-22

Работа остановлена по запросу пользователя; возможен откат change.

## Выполнено (tasks.md отмечены)

- [x] 1.1 `update-host.yaml` — `hosts: gentoo, serial: 1, remote_user: root`, фазы через
  `ansible.builtin.import_role` (`name: host_update, tasks_from: <фаза>`), теги
  `update-sync/plan/apply/configs/python/depclean/restart`; guard задачи под `tags: always`.
  Проверено: `--list-tasks/--list-hosts` — 4 хоста (gate, spc, wpc, eee-linux), assert
  одиночности падает при `--limit gate,spc`, `--limit spc --check` проходит,
  `--tags update-plan` = 3 guard + 1 фаза (статические import'ы наследуют теги).
- [x] 1.2 Assert gate: `update_gate_present | bool`, `when: inventory_hostname == 'gate'`;
  без `-e update_gate_present=yes` падает с текстом, с extra-var проходит.
- [x] 1.3 `portage-update.yaml` удалён (`git rm`, в индексе); `python3 -m unittest discover -s tests` — зелёный.

## Незакоммиченные файлы (кандидаты на откат при отмене)

- `update-host.yaml` — новый.
- `roles/host_update/defaults/main.yaml` — новые переменные (`update_confirm`,
  `update_gate_present`, `update_sync_max_age_hours: 24`, `update_sync_lock_timeout: 3600`,
  `update_log_dir: /var/log/portage/ansible`, `update_apply_flags`, `update_managed_configs`,
  `update_protected_atoms`, `update_restart_gate_units: [sshd.service]`,
  `update_session_gate_units: [ly.service, sddm.service]`).
- `roles/host_update/tasks/` — `guard.yaml` + 7 фаз-заглушек (debug).
- `library/portage_update_plan.py` — рабочий черновик, НЕ закоммичен, тестов нет.
- В индексе git: `D portage-update.yaml` (несколько десятков прочих unrelated M-файлов
  из предыдущих change не трогать).
- Логи на хостах: `spc:/var/log/portage/ansible/update-spc-plan.log`,
  `update-spc-depclean.log` (261 сироту показывает depclean); локальные копии в
  `/tmp/opencode/update-spc-plan.log`, `update-spc-depclean.log`, `plan-spc*.json`.

## Portage_update_plan — состояние черновика

- Режимы `world|depclean|python`; `--ask=n -p`, python: `python-updater --pretend` →
  фолбэк `emerge -p @preserved-rebuild`; depclean rc=1 с сиротами — не ошибка.
- Дельты USE = пометки `%`/`%*` из `emerge -pv` (portage сам помечает изменение
  относительно установленного); сравнение с `/var/db/pkg/<pf>/USE` даёт поля
  `installed_use_found` и `no_installed_record`. Короткие скобки `[0.8.3::gentoo]`
  достраиваются до полного `pf`.
- Ad-hoc на spc (read-only): `world: 346 пакетов, 23 USE-дельт, 0 блоков`;
  `needs_decision: true`; warnings ловят masked jemalloc и «Problems ... world file».
- НЕ сделано: ad-hoc `mode=python`, тесты 2.2, сверка с ручным emerge на gate 2.3,
  фикстуры частично собраны (spc world/depclean).

## Возобновление (если не отменено)

1. `ANSIBLE_LIBRARY=library ANSIBLE_STDOUT_CALLBACK=default ansible spc -m portage_update_plan -a "mode=world"` — воспроизвести план.
2. 2.2: `tests/test_portage_update_plan.py` на фикстурах (`marked_delta`,
   `parse_world_plan` с `%`/`%*` и без, blocks-строки, depclean из зафиксированного лога).
3. 2.3: те же режимы ad-hoc на gate + ручной `emerge -p` для сверки.
4. Далее по groups.md-порядку: sync (3.1), plan-гейт apply detached (4.x), configs (5.x),
   python/depclean/restart (6.x), скилл+команда (7.x), интеграция wpc→spc→gate (8.x).

## Откат (если change отменён)

```bash
git rm --cached -q portage-update.yaml && git checkout -- portage-update.yaml 2>/dev/null || git reset portage-update.yaml
rm -rf roles/host_update update-host.yaml library/portage_update_plan.py
# tasks.md: снять [x] 1.1–1.3 или удалить openspec/changes/gentoo-host-update/ (решает пользователь)
rm -f /tmp/opencode/update-spc-*.log /tmp/opencode/plan-spc*.json /tmp/opencode/depclean-spc.out
```
