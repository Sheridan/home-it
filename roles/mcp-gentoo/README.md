# Роль mcp-gentoo

Деплой конфига и systemd-сервиса MCP-сервера gentoo-пакетных операций
(`app-admin/mcp-gentoo`, live-ebuild из оверлея babylon_5) на хостах
inventory-группы `mcp_gentoo` (сейчас: spc, ai).

Spec: `system/mcp-gentoo`; openspec change: `mcp-gentoo-role`.

## Что делает роль

1. Загружает vault (`vars/vault.yaml`, `include_vars` внутри роли — play.yaml
   на уровне плейбука vault не требует) и проверяет наличие токена хоста
   (`mcp_gentoo.<host>`); нет токена — внятное падение.
2. Проверяет состояние пакета модулем `portage_state` по записи `packages`
   defaults роли (зависимость роли — конвенция трёхслойного манифеста;
   стартовый шаг play.yaml проверяет union `host_packages + group_packages` и
   ролевые зависимости не видит): установленность + USE (`check_keyword: false`
   — live-ebuild с `KEYWORDS=""`, keyword-сверка неприменима). Drift роняет
   прогон с читаемым отчётом. **Роль пакет НЕ ставит и НЕ пересобирает** (spec
   `system/package-manifest`): установка/починка — через mcp-gentoo (MCP) с
   разрешения оператора.
3. Рендерит `/etc/portage/mcp-gentoo.toml` из repo-шаблона (единственный
   источник правды конфигурации; строгая валидация ADR 0033 — все 13 секций /
   52 ключа): `[server].host` = `mcp_gentoo_server_host` (default `internal_0`
   — имя LAN-интерфейса), `[server].token` = vault; режим `0600` (токен —
   секрет; задача под `no_log`, чтобы токен не попадал в вывод/diff).
4. Приводит сервис `mcp-gentoo` к `enabled=yes` + `state=started` (unit
   устанавливается пакетом); при изменении конфига — handler restart.

Задачи template/systemd выполняются с `become` (root): spc/ai допускают
root-ssh и sudo.

## Область прогона

```bash
# проверка (разрешено всегда, read-only):
ansible-playbook play.yaml --check --diff --limit spc,ai --tags mcp_gentoo
# apply — только с явного разрешения оператора (workflow AGENTS.md):
ansible-playbook play.yaml --limit spc,ai --tags mcp_gentoo
```

Vault-токен хоста подставляется из `vars/vault.yaml`; группа `mcp_gentoo` —
guard: хосты вне группы задачи роли пропускают.

## Bootstrap нового хоста (вне Ansible)

Пакет — live-ebuild (`KEYWORDS=""`, `PROPERTIES="live"`) из оверлея
babylon_5 (github.com/Sheridan/babylon_5), поэтому установка — через
MCP/вручную, НЕ задачами Ansible (design D1):

1. Оверлей babylon_5 в `/etc/portage/repos.conf` (babylon_5.conf; на чистом
   хосте — `eselect repository add` или инструменты MCP).
2. `=app-admin/mcp-gentoo **` в `/etc/portage/package.accept_keywords`
   (у live-ebuild нет keyword'ов).
3. `emerge =app-admin/mcp-gentoo-9999` с USE `usb smartctl btrfs`
   (требование оператора: usb+smartctl всем хостам, btrfs — где есть btrfs;
   root-fs spc/ai — btrfs). Ebuild ставит systemd-unit и
   `/etc/portage/mcp-gentoo.toml` (копия example, `0600`); `pkg_postinst`
   генерирует ключ только если в конфиге ещё плейсхолдер
   `dev-placeholder-not-a-real-token` (grep-страж) — наш repo-рендер с
   валидным токеном пропустит keygen.
4. Токен в vault: запись `mcp_gentoo.<host>` в `vars/vault.yaml`
   (`ansible-vault edit`).
5. Хост в группу `[mcp_gentoo]` в `inventory.ini`. Запись пакета
   (`=app-admin/mcp-gentoo-9999`, `check_keyword: false`, USE
   `usb smartctl btrfs`) — в defaults роли (`packages`), записей в host_vars
   не требуется.
6. Выкатка роли: сначала `--check --diff`, затем apply (с разрешения
   оператора).

Портage-конфиг (repos.conf, accept_keywords) — домен MCP (spec
`system/portage`), Ansible его не трогает.

## Синхронизация шаблона при обновлении пакета

Конфиг строгий: отсутствующий или лишний ключ роняет старт сервиса. Шаблон —
посекционная копия `deployment/config.example.toml` из пакета (commit источника
зафиксирован в шапке шаблона; на момент создания change'а — `2116efe`).
Шаблонизируются только `[server].host` и `[server].token`.

При обновлении mcp-gentoo, меняющем требуемый набор ключей конфига, шаблон
**в той же операции** правится (обновление пакета идёт через LLM/MCP — одна
операция, два места правки: пакет + шаблон), до перезапуска сервиса; иначе
сервис не стартнёт на строгой валидации (spec: «Шаблон конфига согласован с
версией пакета»).

## CONFIG_PROTECT

`/etc/portage/mcp-gentoo.toml` — пакетный файл (ebuild ставит его через
`insinto`/`newins`, под CONFIG_PROTECT). Ansible-рендер = «admin-modified»:
при upgrade'ах emerge сохранит наш файл и может создать копию `.cfg-####`
(ebuild это предусматривал). Шум терпим; следующий прогон роли нормализует
файл, унаследованные `.cfg-####` можно удалить вручную.

## Ротация токена

`opencode.json` на control-machine хранит те же bearer-токены подключений
mcp-gentoo (spc/ai). При ротации токена в vault — после выкатки роли
вручную синхронизировать `opencode.json` (вне scope роли).
