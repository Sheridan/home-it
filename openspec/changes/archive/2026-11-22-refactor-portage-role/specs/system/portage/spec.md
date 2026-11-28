# Spec Delta

## ADDED Requirements

### Requirement: make.conf полностью выводится из данных репозитория
Роль SHALL рендерить `/etc/portage/make.conf` целиком из переменных репозитория (пути портижа, USE-блоки, таргеты, зеркала); любое настройка хоста, влияющая на make.conf, SHALL быть выражена переменными (defaults/group_vars/host_vars), чтобы повторный прогон роли не терял настройки хоста и не требовал ручных правок файла.

#### Scenario: Идемпотентность прогона
- **WHEN** роль portage применена к spc (`--limit spc --tags portage`) и прогон повторён
- **THEN** второй прогон даёт `changed=0` по всем задачам роли, содержимое make.conf не меняется

#### Scenario: Пути портижа хоста в данных
- **WHEN** хост использует portdir/distdir на сетевом хранилище
- **THEN** значения заданы в `host_vars/<хост>/portage.yaml` (`directoryes.portdir`/`distdir`) и присутствуют в отрендеренном make.conf после любого прогона

### Requirement: Глобальные USE-флаги соответствуют собранной системе
В глобальный `USE` SHALL попадать флаг, включённый во все установленные пакеты с этим флагом в `IUSE`, за исключением пакетов с атомарным выключением в `package.use`; флаги, противоречащие истинному состоянию (глобально включены, но не включены ни в одном собранном пакете и не имеют атомарных исключений), SHALL из глобального USE удаляться; изменение USE не SHALL запускать автоматическую перестройку world.

#### Scenario: Общий флаг добавлен
- **WHEN** флаг (например `nls`, `ssl`, `pipewire`, `webp`) включён во всех подходящих установленных пакетах
- **THEN** он присутствует в отрендеренном make.conf

#### Scenario: Исключение атомарно в package.use
- **WHEN** флаг включён глобально, но у отдельного пакета выключен строкой вида `cat/pkg -flag` в package.use (ceph `-fuse`, lazarus `-gtk`, hdf5 `-threads`)
- **THEN** флаг остаётся в глобальном USE, исключение не переносится в make.conf

#### Scenario: Флаг противоречит системе
- **WHEN** флаг глобально включён, но не включён ни в одном установленном пакете с ним в IUSE и не имеет package.use-исключений (исторический `pulseaudio` после перехода на pipewire)
- **THEN** флаг удалён из глобального USE данных роли

### Requirement: Актуальные списки таргетов
Роль SHALL рендерить `PYTHON_TARGETS`/`PYTHON_SINGLE_TARGET`, `RUBY_TARGETS`, `PERL_FEATURES`, `GUILE_SINGLE_TARGET`, `LLVM_TARGETS` из переменных роли со значениями, соответствующими интерпретаторам, реально установленным на хостах; USE-EXPAND-флаги SHALL попадать в профильные переменные, а не в `USE=`; мёртвые таргеты (удалённые из дерева интерпретаторы) в данных роли SHALL отсутствовать.

#### Scenario: PYTHON_TARGETS соответствует системе
- **WHEN** на spc собраны пакеты с `python_targets_python3_11/12/13/14` и single `python3_13`
- **THEN** в make.conf отрендерены те же значения (без python2_7/3_6-3_9)

### Requirement: Layman не используется
Роль SHALL НЕ устанавливать layman, НЕ ссылайся на `/var/lib/layman/make.conf` и SHALL удалять `app-portage/layman` с хостов через запись состояния `absent` в списке пакетов; оверлеи подключаются через `eselect-repository`/repos.conf.

#### Scenario: Деплой на хост с layman
- **WHEN** портage-роль применяется к хосту, где layman установлен
- **THEN** пакет удаляется, в make.conf нет строки `source /var/lib/layman/make.conf`, прогон не падает на отсутствующем в дереве layman

### Requirement: CPU_FLAGS_X86 без токенов архитектуры
Вычисляемый `CPU_FLAGS_X86` SHALL содержать только имена флагов процессора; служебные токены формата cpuid2cpuflags (например `*/*`) SHALL отфильтровываться.

#### Scenario: Новый формат cpuid2cpuflags
- **WHEN** cpuid2cpuflags печатает `*/* CPU_FLAGS_X86: aes avx ...`
- **THEN** в make.conf попадает `CPU_FLAGS_X86="aes avx ..."` без `*/*`
