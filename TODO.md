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

- Делегация `sheridan-home.ru`: 4 из 5 NS мертвы (REFUSED/timeout, проверено
  2026-12-22), живой только NS на динамическом IP gate. Влияет на надёжность
  DNS-01 валидации Let's Encrypt и публичного DNS в целом; варианты — чистка
  делегации у регистратора или оживление secondaries (see openspec change
  `letsencrypt-renewal`, design D2 и риски).
- Мониторинг истечения TLS-сертификатов (telegraf x509_certificate plugin /
  observer-алерт): wildcard-сертификат протух на 16 дней незамеченным
  (2026-12).
- Ручные nginx-сайты на gate вне контроля repo (вскрыт 2026-12-22 при
  `letsencrypt-renewal`): в `/etc/nginx/sites/` лежат `alice.conf`,
  `cephos.conf` (с заголовком «Managed by ansible», хотя шаблона в repo нет),
  `mcmap.conf`, `test.conf` (осколки «# managed by Certbot» от старого
  installer'а) — codify в роль nginx или удалить. Symlink `cephos.live.conf`
  (мёртвый домен; ссылкался на удалённый сертификат — nginx молча отказывался
  перечитывать конфиг при reload) удалён 2026-12-22.
- Сиротский zone-файл на gate `/etc/bind/pri/xn--d1aacby7c9a.xn--p1ai.zone`
  (домен `дедушке.рф`, файл от января 2022, на named.conf не ссылается,
  в repo отсутствует) — кандидат на удаление.
- Структурная хрупкость dyn-зон BIND на gate (инцидент 2026-12-22): zone-файл
  рендерится с epoch-серийным, а журнал динамических обновлений
  (`/var/bind/dyn-*`) переживает ре-рендер со старым базовым серийным → после
  полного рестарта named «journal out of sync with zone» → зона НЕ грузится
  (сорвалось sheridan-home.local, internal DNS лежал ~10 мин; починка: отложить
  журнал + `rndc reload`, dyn_dns перепубликовал AAAA сам). Тот же риск теперь
  и у `sheridan-home.ru` (журнал `dyn-sheridan-home-ru` появится после первого
  DNS-01). Нужен структурный фикс: freeze/thaw или неразрывный серийный при
  ре-рендере dyn-зон (см. требование журнала в спеке `gate/dns`).
- Новый code review всей инфраструктуры → чистка deprecated и прочего по его итогам.
  Реестр устаревших мест (источник записей для будущих change'ов) — `DEPRECATION.md` в корне repo.
