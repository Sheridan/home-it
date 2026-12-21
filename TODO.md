# Home IT — открытые вопросы и будущие работы

План перевода управления инфраструктурой на LLM выполнен (2026-12-21): шаги #1–#6 —
openspec changes `add-portage-state-module`, `package-manifest`, `rewrite-portage-spec`,
`merged-vars-removal`, `llm-workflow`, `mcp-gentoo-role` (архив:
`openspec/changes/archive/`). Постоянные контракты — в `openspec/specs/`
(`workflow/llm-operations`, `system/package-manifest`, `system/mcp-gentoo`,
`system/portage`). Здесь — только несделанное.

## Открытые вопросы (решать внутри соответствующих change'ов)

- `homed_zigbee_key` — литерал (~34 символа, не placeholder) в открытом
  `roles/homed/defaults/main.yaml`, похож на настоящий ключ: перенести в `vars/vault.yaml`
  (по образцу существующих записей), в defaults оставить jinja-ссылку. Отдельная мелкая
  правка, не часть merged-vars-removal (роль homed консёрнов merged_vars не потребляет).
- Аддитивность `group_packages` между несколькими группами хоста: без merged_vars победит одна группа
  по приоритету Ansible (не слияние). Нужно ли сложение?
- Bootstrap нового Gentoo-хоста (`gentoo-install.yaml`): сначала `emerge app-admin/mcp-gentoo` через
  ssh/ansible, затем передача управления MCP. (Порядок bootstrap описан в
  `roles/mcp-gentoo/README.md`; для gate/eee-linux — отдельный change.)
- Group-дрейф манифеста `group_vars/gentoo.yaml` (вскрыт при верификации
  `mcp-gentoo-role`, 2026-12-21): spc — не установлен `bind-tools`; ai — `systemd`
  без USE `policykit,cryptsetup`, не установлены `jq/bind-tools/nmap/whois/tcpdump/
  telnet-bsd`, `pciutils` без USE `dns` (ai не покрыт `deploy-*.yaml`). Роняет
  полный прогон `play.yaml` (без тегов) на spc/ai. Починка — отдельный change
  (через MCP, с разрешения оператора).
- Подключение к ai: только root-ssh (ключ sheridan не разложен); прогоны play.yaml
  на ai — с `-u root`. Возможная правка: `ansible_user` в group_vars или раскладка
  ключа.

## Будущие работы

- Новый code review всей инфраструктуры → чистка deprecated и прочего по его итогам.
  Реестр устаревших мест (источник записей для будущих change'ов) — `DEPRECATION.md` в корне repo.
  (Старый `CODE_REVIEW-2026-11-30.md` не используется.)
