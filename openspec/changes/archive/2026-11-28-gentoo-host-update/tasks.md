# Tasks

## 1. Каркас плейбука и расчистка

- [x] 1.1 Создать `update-host.yaml` (hosts: gentoo, serial: 1, remote_user root, пустые блоки фаз с тегами update-sync/update-plan/update-apply/update-configs/update-python/update-depclean/update-restart) и проверить `ansible-playbook update-host.yaml --list-tasks --list-hosts`, а также assert одиночности: `--limit gate,spc` должен падать на assert до любых мутаций, `--limit spc --check` — проходить
- [x] 1.2 Добавить в каркас assert присутствия для gate (`-e update_gate_present=yes` обязателен для `inventory_hostname == gate`) и проверить: прогон `--limit gate --check` без extra-var падает с текстом вопроса, с extra-var проходит
- [x] 1.3 Удалить `portage-update.yaml` и проверить, что `grep -rn "layman" *.yaml roles/` не находит ссылок в плейбуках, а `python3 -m unittest discover -s tests` зелёный

## 2. Модуль плана обновлений

- [ ] 2.1 Создать `library/portage_update_plan.py` (режимы: world-plan с `--changed-use --update --deep -v`, depclean-plan, python-plan; разбор атомов, сравнение USE с `/var/db/pkg/<pf>/USE`, структурированный вывод дельт; поддержка check_mode — pretend не мутирует) и проверить ad-hoc запуском на spc: `ansible spc -m portage_update_plan -a "mode=world"` возвращает валидную JSON-структуру
- [ ] 2.2 Написать `tests/test_portage_update_plan.py` на записанных реальных выводах emerge (с spc и gate: случай с USE-дельтой, случай без дельт, случай blocker-строк, depclean-вывод) и проверить `python3 -m unittest discover -s tests -v`
- [ ] 2.3 Проверить модуль на gate ad-hoc-запуском world-plan и depclean-plan и убедиться, что дельты/сироты сходятся с ручным `emerge -p` (read-only сверка)

## 3. Фаза sync

- [ ] 3.1 Реализовать задачу update-sync: свежесть по `mtime(<portdir>/metadata/timestamp.x)` (portdir из `merged_vars.portage.directoryes.portdir` с default `/var/db/repos/gentoo`), `flock` на файле блокировки по пути портдира с таймаутом, `emerge --sync` внутри; проверить на spc дважды подряд: первый прогон меняет/пропускает по фактическому возрасту, немедленный второй даёт skip по свежести (прочитать `timestamp.x` до/после ad-hoc stat)

## 4. Фаза apply

- [ ] 4.1 Реализовать update-plan как гейт Д2: лог `/var/log/portage/ansible/update-<host>-plan.log`, остановка задачей «нужно решение» при непустых USE-дельтах без `update_confirm=yes`; проверить на spc ad-hoc plan-выводом: при наличии дельт повтор с `--check` показывает сценарий остановки без мутаций
- [ ] 4.2 Реализовать update-apply: detached-сборка `systemd-run --unit=homeit-update-<host> --collect` c tee-логом, поллинг `systemctl is-active`, по завершении — коды и упавшие атомы с путями к `build.log`; проверить полным реальным прогоном фазы на wpc (первый тренировочный хост): сборка выживает, если сессия запускавшего прервана на середине (имитировать: закрыть соединение, дождаться завершения юнита, лог полон)
- [ ] 4.3 Добавить идемпотентность apply: повторный прогон при не изменённом мире даёт «нечего делать» без мутаций; проверить повторным `--limit wpc --tags update-apply` сразу после успешной сборки

## 5. Фаза configs

- [ ] 5.1 Реализовать сбор и GC pending-конфигов: `find /etc -name '._cfg*'`, группировка по цели, удаление промежуточных с перечнем в отчёт, аномалии нумерации — в эскалацию; проверить на gate: прогон оставляет ровно по одному `._cfg` на целевой файл (до/после — ad-hoc `find | wc -l`), живой `._cfg` соответствует последней версии пакета
- [ ] 5.2 Создать `tools/update-managed-configs.py` (сбор template/file-dest'ов из deploy-плейбуков gentoo-группы в кандидаты `update_managed_configs`) и проверить: вывод скрипта на текущем репо содержит `/etc/grafana/grafana.ini`, `/etc/ssh/sshd_config`, `/etc/sudoers`; результат курируется руками в `group_vars/gentoo/host_update.yaml`
- [ ] 5.3 Реализовать триаж по владению (владеяемый: slurp последних `._cfg` и целевых файлов наружу, хост не тронут; новый: батч-список; локальный: дифф наружу) и проверить на gate `--check --diff`: ни одна задача не изменила файл, выход содержит разбор по трём категориям, sshd/sudoers помечены красным флагом
- [ ] 5.4 Проверить цикл применения на локальном невладеяемом конфиге с pending на wpc: осмысленная запись merged-файла + удаление `._cfg`, после следующего обновления пакета portage снова создал `._cfg` (наблюдать при последующих прогонах)

## 6. Фазы python, depclean, restart

- [ ] 6.1 Реализовать update-python: детект нового слота по pending `python-exec.conf`, план пакетов старых слотов, применение по `update_confirm=yes` (запись conf + `python-updater` detached, фолбэк `@preserved-rebuild`), `--exclude` из `update_protected_atoms` для spc; проверить на spc реальным обнаружением: свежий `._cfg0003_python-exec.conf` порождает план и не применяет без confirm
- [ ] 6.2 Реализовать update-depclean: `-p` план через модуль (2.1), объяснимый вывод атомов, применение только по confirm с `--exclude` защитного списка; проверить на gate: план адхок- прогоном сверить с ручным `emerge -p --depclean`, применение без confirm не запускается (проверить по `--check`)
- [ ] 6.3 Реализовать update-restart: скан `/proc/*/maps` на deleted-libs в `/usr/lib*`, pid→unit через cgroup, три класса по переменным (`update_restart_gate_units`, `update_session_gate_units`, прочие), авто-рестарт прочих с отчётом; проверить на wpc: после сборки с обновлённой lib процесс-владелец в отчёте, юнит перезапущен, гейт-юниты не тронуты без confirm
- [ ] 6.4 Добавить процедуру sshd-рестарта: `sshd -t` до, `backup: yes` записи, рестарт, проверочное свежее ssh-соединение, откат бэкапа при провале; проверить на wpc (ssh критичен везде) реальным рестартом sshd: текущая сессия жива, новое соединение устанавливается, `sshd -t` в логе задачи

## 7. Скилл и команда

- [ ] 7.1 Создать `.agents/skills/update-gentoo-host/SKILL.md` (порядок фаз 1–7 + reboot-гейт, тексты гейтов и объяснений: `пакет: -флаг/+флаг`, «почему сирота», python-последствия, радиусы рестартов; разбор сбоев по build.log/emerge --info; «все gentoo» = последовательно с flock-обёрткой, gate = flock + присутствие; команды запуска каждой фазы ровно в форме AGENTS.md) и проверить: `description` позволяет автопоиск, текст покрывает все требования спека `system/host-update` (пройти по чек-листу требований)
- [ ] 7.2 Создать `.opencode/commands/update-gentoo-host.md` (тело — одна инструкция загрузить скилл и хост `$1`, без тела процедуры) и проверить вызовом `/update-gentoo-host spc`: агент загрузил скилл и начал с фазы sync-проверки

## 8. Интеграционная верификация

- [ ] 8.1 Провести полный тренировочный цикл на wpc (полное обновление со всеми гейтами, включая разбор реального сбоя сборки, если возникнет) и зафиксировать в заметках: фазы отработали, гейты не пропускались молча, отчёты содержат обещанные секции
- [ ] 8.2 Провести цикл на spc с проверкой щита агента (python-слот/защитные атомы не удалены при живом стеке, сессия агента пережила все фазы)
- [ ] 8.3 Провести цикл на gate с физическим присутствием: пред-гейт отработал, sshd-проверки прошли, эксклюзивность (flock) блокировала параллельную попытку на другом хосте

## Workflow follow-up

- После успешных 8.1–8.3: `openspec archive` изменения, синхронизация спеков проекта.
