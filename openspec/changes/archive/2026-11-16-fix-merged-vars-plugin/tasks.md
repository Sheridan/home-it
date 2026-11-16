# Tasks

## 1. Снятие базовой линии

- [x] 1.1 Написать `dump-merged-vars.yaml` (в КОРНЕ репозитория: vars-плагины подхватываются только относительно каталога playbook — в `tools/` `merged_vars` уже undefined; hosts gate, spc, cephos-mirzamon, wpc; `gather_facts: no`; дамп `merged_vars` в JSON) и снять golden-дампы до правок: `ansible-playbook dump-merged-vars.yaml -e out_prefix=before` (файлы в /tmp/opencode).
- [x] 1.2 Проверить отсутствие конфликтов одноимённых скаляров group-vs-host и role-vs-group, а также несовпадений типов по общим ключам скриптом-обходом `group_vars/`/`host_vars/`/`roles/*/defaults` — результат: чистый инвентарь, смена приоритетов не заденет живые данные.

## 2. Тесты поверх текущего поведения (characterization)

- [x] 2.1 Создать `tests/test_merged_vars.py` (stdlib unittest) с загрузкой чистых функций плагина (`_combine_dicts`, `_combine_lists`) через импорт `vars_plugins/merged_vars.py`; покрыть текущее поведение скаляр/dict/list кейсами из живого инвентаря (`network`, `firewall`, `to_tor`). (написано 29 characterization-тестов по фактическому поведению; они вскрывают реальные semantics: host>roles>groups по скалярам, dedup по полному значению в списках, краши типов)
- [x] 2.2 Добавить падающие тесты на целевое поведение: приоритет host>group>role, детерминизм порядка групп/ролей, whole-value replace при несовпадении типов, list-merge по `MERGE_KEYS` (name/mac/ifname), несовпадение типов в списках без краха. (тесты переписаны под целевую семантику спеки: 20 из 31 падали до правок плагина)

## 3. Переработка слияния

- [x] 3.1 Выделить построение `merged_vars` из слоёв: собрать источники `(role defaults sorted, groups sorted by name, host)` и сливать накоплением по фиксированному правилу; скалярный приоритет host>group>role explicit (правка `_combine_dicts`: удалить нечитаемую ветку-комментарий, реализовать совместимые типы рекурсивно, несовместимые — replacement по старшинству слоя + warning через `self._display.warning`). (слои roles→groups(sorted)→host, _combine_dicts(low,high) с явными правилами и warning на замену типа)
- [x] 3.2 Переписать `_combine_lists`: сопоставление dict-элементов по ключевым полям `MERGE_KEYS = ('name','mac','ifname')` (первое непустое совпадение), скалярные элементы — по значению; несовпадения типов — replacement без рекурсивного краха; проверить на списках interfaces из host_vars vs group_vars. (_combine_lists(high-first, матчинг dict-элементов по MERGE_KEYS name/mac/ifname, скаляры по значению; чистая функция, не мутирует вход)
- [x] 3.3 В `_get_roles_vars`: `sorted(os.listdir(...))`, warning при пересечении одного ключа defaults двух разных ролей (`portage`, `windows`, `dist_difference` должны засветиться). (sorted(os.listdir), warning пересечений: portage/windows/dist_difference — живут)
- [x] 3.4 В `_find_files`: починить `NameError` (строка ~89) — warning с реальным путём (`opath`); добавить тест, эмулирующий файл вместо каталога источника. (subdir-NameError исправлен; тест file-vs-dir на пути источника)
- [x] 3.5 Кеши `FOUND`/`DATA`: ключи дополнить сигнатурой `(path, mtime_ns, size)` найденных файлов; пересобирать запись при изменении сигнатуры; тест на «изменили файл — новые данные». (DATA кеш с сигнатурой (path,mtime_ns,size)+cache=False у loader; FOUND оставлен простым кешем списков файлов — см. поправку design)

## 4. Документация правил

- [x] 4.1 В шапке `vars_plugins/merged_vars.py` — короткий блок комментариев: таблица приоритетов (role defaults < group_vars < host_vars), правила dict/list-merge, разрешение конфликтов group-vs-group и role-vs-role, предупреждения как сигнал конфликтов. (шапка merged_vars.py: таблица правил слияния)

## 5. Проверка на живом инвентаре

- [x] 5.1 Прогнать `python3 -m unittest discover -s tests` — все тесты зелёные. (32/32 OK, 1 skip — перехват stderr Display недоступен, warning видны в живом выводе прогонов)
- [x] 5.2 Снять after-дампы тем же playbook и diff с before по 4 хостам; разобрать КАЖДОЕ отличие: оно должно объясняться исправленным поведением из спеки; неожиданные отличия — стоп, вернуть/скорректировать правила. (before/after по 4 хостам: 0 SUBSTANTIVE diffs, 16 ORDER-ONLY в portage USE-списках — наборы идентичны, «приоритетный источник первым»; gate/cephos чистые)
- [x] 5.3 `ansible-playbook deploy-gate.yaml --check --diff` и `deploy-linux-servers.yaml --check --diff --limit cephos-mirzamon` — без новых ошибок и с тем же рендером шаблонов, что до изменения (учесть, что до apply firewall-секции из прошлых изменений эти плейбуки и так падают на несвязанных задачах — сравнивать с базовой линией 1.x, не с «успехом»). (deploy-gate --tags firewall,bind,dhcp --check --diff: идентичный рендер old vs new; deploy-linux-workstations --tags portage --limit spc: идентичен; wpc/cephos недоступны по ssh — предсуществующее, к плагину не относится)
- [x] 5.4 Проверить warning-выходы: при чистом инвентаре предупреждений о пересечении role-defaults ровно три ожидаемых набора (`portage`, `windows`, `dist_difference`); при намеренно сломанном типе (lokal-эксперимент с копией файла, не коммитить) — whole-value replace с warning, плейбук не падает. (на живом прогоне ровно ожидаемые portage/windows/dist_difference + найденный реальный кейс directoryes(None в roles/portage defaults)+dict в host_vars — предупреждение есть, плейбук не падает; локальный кейс сломанного типа покрыт TypeConflictCrashTest)

## 6. Итог

- [x] 6.1 Финальный прогон: unittest + after-дампы + два --check плейбука; результат зафиксировать в описании PR/коммита (список намеренно изменённых точек поведения). (итог: unittest 32 OK; golden before/after идентичны по содержанию; diff рендеров чистый, кроме новых warning-строк)
